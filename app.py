import os, io, re, json, time, math, sqlite3, random, string, threading, socket, ssl, ipaddress, urllib.request, urllib.error, base64, datetime
import numpy as np, pandas as pd, joblib, shap
from urllib.parse import urlparse, quote, urlencode
from html.parser import HTMLParser
from fastapi import FastAPI, UploadFile, File
from fastapi.responses import HTMLResponse
from fastapi.staticfiles import StaticFiles
from fastapi.middleware.cors import CORSMiddleware
import uvicorn
from pydantic import BaseModel
from sklearn.model_selection import train_test_split
from sklearn.linear_model import LogisticRegression
from sklearn.ensemble import RandomForestClassifier
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler
from sklearn.metrics import (roc_auc_score, average_precision_score, roc_curve, confusion_matrix,
                             precision_score, recall_score, f1_score)
from xgboost import XGBClassifier
try:
    import phonenumbers                      # pip install phonenumbers (Google ki free offline library)
    from phonenumbers import carrier, geocoder, PhoneNumberType as PT
except ImportError:
    phonenumbers = None
    carrier = geocoder = PT = None

os.makedirs("models", exist_ok=True)

# Model ka version. Features change karo to isko badha do, purana model auto-retrain ho jayega.
URL_VERSION = 5

# ---------------------------------------------------------------- URL features
KEYWORDS = ["login","verify","secure","account","update","bank","confirm","password",
            "signin","wallet","paypal","upi","kyc","bonus","free","gift"]
SHORTENERS = {"bit.ly","tinyurl.com","t.co","goo.gl","is.gd","ow.ly","cutt.ly","rb.gy"}
BAD_TLDS = {"xyz","top","tk","ml","ga","cf","gq","click","country","work","zip","icu","buzz"}

# Brand -> unki asli (official) domains. Agar brand ka naam kisi aur domain pe mila = impersonation.
BRANDS = {
    "paypal": {"paypal.com"}, "sbi": {"sbi.co.in", "onlinesbi.sbi", "onlinesbi.com"},
    "hdfc": {"hdfcbank.com"}, "icici": {"icicibank.com"}, "amazon": {"amazon.in", "amazon.com"},
    "netflix": {"netflix.com"}, "irctc": {"irctc.co.in"}, "apple": {"apple.com", "icloud.com"},
    "google": {"google.com", "google.co.in"}, "microsoft": {"microsoft.com", "live.com", "office.com"},
    "facebook": {"facebook.com"}, "instagram": {"instagram.com"}, "whatsapp": {"whatsapp.com"},
    "paytm": {"paytm.com"}, "phonepe": {"phonepe.com"}, "flipkart": {"flipkart.com"},
}
# Trusted domains = saare brand domains + kuch aur famous safe sites
TRUSTED = set().union(*BRANDS.values()) | {"github.com", "wikipedia.org", "python.org", "youtube.com",
                                           "linkedin.com", "stackoverflow.com", "x.com", "twitter.com",
                                           "instagram.com", "gmail.com", "outlook.com", "yahoo.com",
                                           "telegram.org", "spotify.com", "snapchat.com", "reddit.com",
                                           "zoom.us", "dropbox.com", "swiggy.com", "zomato.com",
                                           "myntra.com", "ebay.com", "adobe.com", "tiktok.com",
                                           "hotstar.com", "jio.com", "airtel.in", "gpay.app"}
TRUSTED_SUFFIX = (".gov.in", ".nic.in", ".gov", ".edu", ".ac.in")   # inhe koi bhi register nahi kar sakta
SLD = {"co", "com", "org", "net", "gov", "ac", "edu", "nic"}
LEET = str.maketrans("0135", "oles")                                  # paypa1 -> paypal

def registered_domain(host):
    # "login.paypal.com.evil.xyz" -> "evil.xyz",  "x.sbi.co.in" -> "sbi.co.in"
    parts = host.split(".")
    if len(parts) >= 3 and parts[-2] in SLD and len(parts[-1]) == 2:
        return ".".join(parts[-3:])
    return ".".join(parts[-2:]) if len(parts) >= 2 else host

def is_trusted(host):
    return registered_domain(host) in TRUSTED or host.endswith(TRUSTED_SUFFIX)

def brand_mismatch(host, path):
    # 1 = URL kisi brand ka naam use kar raha hai lekin domain brand ka asli nahi hai
    reg = registered_domain(host)
    toks = re.split(r"[^a-z0-9]+", normalize_host(host).translate(LEET))
    for b, official in BRANDS.items():
        if reg in official:
            continue
        for t in toks:
            if t == b or (len(b) >= 6 and b in t) or \
               (t.startswith(b) and any(t[len(b):].startswith(k) for k in KEYWORDS)):
                return 1
        if reg not in TRUSTED and len(b) >= 6 and b in path.lower():
            return 1
    return 0

LABELS = sorted({d.split(".")[0] for d in TRUSTED if len(d.split(".")[0]) >= 4})

# Optional: data/top_domains.txt (Tranco top sites) dalo to wo bhi trusted ho jayenge (pehle 10000 hi)
if os.path.exists("top-1m.csv"):
    with open("top-1m.csv", encoding="utf-8") as _f:
        TRUSTED |= {l.strip().split(",")[-1].lower() for l in _f.readlines()[:10000] if l.strip()}

# Homoglyph: Cyrillic/Greek letters jo English jaise dikhte hain (аpple.com me pehla 'a' Cyrillic hai)
CONF = str.maketrans({"\u0430": "a", "\u0435": "e", "\u043e": "o", "\u0440": "p", "\u0441": "c",
                      "\u0445": "x", "\u0443": "y", "\u0456": "i", "\u0455": "s", "\u0458": "j",
                      "\u03bf": "o", "\u03b1": "a"})

def normalize_host(host):
    try:
        h = host.encode("ascii").decode("idna") if "xn--" in host else host     # punycode -> asli unicode
    except Exception:
        h = host
    return h.translate(CONF)

def edit_distance(a, b):
    # Levenshtein: kitne chhote changes (add/delete/replace) se a, b ban jaye
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        cur = [i]
        for j, cb in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[j-1] + 1, prev[j-1] + (ca != cb)))
        prev = cur
    return prev[-1]

def collapse(s):
    return re.sub(r"(.)\1+", r"\1", s)       # gooogle -> gogle, google -> gogle (dono same)

def lookalike(host):
    # 0 = normal, 1 = famous site ki galat spelling (gooogle, paypa1), 2 = naam se milta-julta (insta, googlecare)
    if not host or is_trusted(host):
        return 0
    norm = normalize_host(host)
    raw_label = registered_domain(norm).split(".")[0]
    label = raw_label.translate(LEET)
    if len(label) < 4:
        return 0
    for t in LABELS:
        if label == t:
            # google.xyz = same naam (brand_mismatch pakdega). paypa1 / аpple (homoglyph) = nakli spelling
            return 1 if (raw_label != t or norm != host) else 0
        if collapse(label) == collapse(t):
            return 1
        if len(t) >= 5 and edit_distance(label, t) <= (2 if len(t) >= 7 else 1):
            return 1
        if len(label) >= 5 and len(t) > len(label) and edit_distance(label, t[:len(label)]) <= 1:
            return 1                                # instaa ~ insta(gram): chhota nakli rup
        if t.startswith(label) or (len(t) >= 5 and label.startswith(t) and len(label) <= len(t) + 4):
            return 2
    return 0

def entropy(s):
    return -sum((s.count(c)/len(s))*math.log2(s.count(c)/len(s)) for c in set(s)) if s else 0.0

def normalize(url):
    url = url.strip()
    return url if re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*://", url) else "http://" + url

def extract(url):
    u = normalize(url); p = urlparse(u)
    host = (p.hostname or "").lower(); path = p.path or ""; q = p.query or ""
    parts = host.split("."); tld = parts[-1] if parts else ""
    reg = registered_domain(host)
    try: has_port = int(p.port is not None)
    except ValueError: has_port = 1
    low = u.lower()
    sub = host[:-len(reg)].strip(".") if host.endswith(reg) else ""      # subdomain wala hissa
    pq = (path + "?" + q).lower()
    return {
        "url_length": len(u), "host_length": len(host), "path_length": len(path) + len(q),
        "num_dots": host.count("."), "num_hyphens": host.count("-"),
        "num_digits_host": sum(c.isdigit() for c in host),
        "digit_ratio": sum(c.isdigit() for c in u) / max(len(u), 1),
        "num_special": len(re.findall(r"[@?&=%_~#]", u)), "has_at": int("@" in p.netloc),          # sirf domain wale hisse ka @ (path ka @ normal hai)
        "subdomain_depth": max(len(parts) - len(reg.split(".")), 0),
        "is_ip_host": int(bool(re.fullmatch(r"\d{1,3}(\.\d{1,3}){3}", host))),
        "uses_https": int(p.scheme == "https"), "has_port": has_port,
        "keyword_count": sum(k in low for k in KEYWORDS), "is_shortener": int(host in SHORTENERS),
        "bad_tld": int(tld in BAD_TLDS), "host_entropy": entropy(host),
        "double_slash_path": int("//" in path), "punycode": int("xn--" in host),
        "brand_mismatch": brand_mismatch(host, path),
        "lookalike_domain": lookalike(host),
        "idn_homoglyph": int((not host.isascii()) or ("xn--" in host)),
        "tld_in_subdomain": int(any(l in {"com", "net", "org", "co", "gov", "edu", "in"} for l in sub.split("."))),
        "domain_in_path": int(bool(re.search(r"(https?:|https?%3a|www\.|[a-z0-9-]{3,}\.(com|net|org|in)(/|$|\?|&))", pq))),
        "suspicious_ext": int(bool(re.search(r"\.(exe|apk|scr|msi|bat|jar|dmg|zip|rar)(\?|$)", path.lower()))),
        "encoded_chars": len(re.findall(r"%[0-9a-fA-F]{2}", u)),
        "long_digit_run": int(bool(re.search(r"\d{6,}", host))),
        "has_redirect_param": int(bool(re.search(r"[?&](url|redirect|redir|next|return|goto|dest|link|continue)=", low))),
    }

URL_NAMES = list(extract("http://a.com").keys())
def vector(url): f = extract(url); return [f[n] for n in URL_NAMES]

URL_TEXT = {
    "url_length": lambda v: f"URL is {int(v)} characters long (long URLs hide the real domain)",
    "host_length": lambda v: f"Domain name is {int(v)} characters long",
    "path_length": lambda v: f"Path and query are {int(v)} characters long",
    "num_dots": lambda v: f"{int(v)} dots in the domain",
    "num_hyphens": lambda v: f"{int(v)} hyphens in the domain (common in fake brand names)",
    "num_digits_host": lambda v: f"{int(v)} digits in the domain",
    "digit_ratio": lambda v: f"{v:.0%} of the URL is digits",
    "num_special": lambda v: f"{int(v)} special characters (@ ? & = % _ ~ #)",
    "has_at": lambda v: "Contains '@', which can hide the real destination" if v else "No '@' in the URL",
    "subdomain_depth": lambda v: f"Subdomain depth is {int(v)}",
    "is_ip_host": lambda v: "Uses a raw IP address instead of a domain" if v else "Uses a normal domain name",
    "uses_https": lambda v: "Uses HTTPS" if v else "Does not use HTTPS",
    "has_port": lambda v: "Uses an unusual port" if v else "No unusual port",
    "keyword_count": lambda v: f"{int(v)} suspicious keywords (login, verify, bank, kyc ...)",
    "is_shortener": lambda v: "Link shortener hides the real destination" if v else "Not a link shortener",
    "bad_tld": lambda v: "Domain ending is often used for throwaway sites" if v else "Common domain ending",
    "host_entropy": lambda v: f"Domain looks random (entropy {v:.2f})",
    "double_slash_path": lambda v: "Has '//' inside the path" if v else "Clean path",
    "punycode": lambda v: "Uses punycode (possible look-alike characters)" if v else "No look-alike characters",
    "brand_mismatch": lambda v: "Uses a famous brand name on a domain that is not the brand's" if v else "No brand impersonation found",
    "lookalike_domain": lambda v: ("Domain is a misspelling of a famous site" if v == 1 else
                                   "Domain name imitates a famous site" if v == 2 else "Does not imitate a famous site"),
    "idn_homoglyph": lambda v: "Uses look-alike (non-English) characters" if v else "Plain English characters only",
    "tld_in_subdomain": lambda v: "Fake '.com' / '.in' hidden inside the subdomain" if v else "No fake domain ending in subdomain",
    "domain_in_path": lambda v: "Another web address is hidden inside the path" if v else "No hidden address in the path",
    "suspicious_ext": lambda v: "Link points to a downloadable file (.exe, .apk, .zip ...)" if v else "Not a file download",
    "encoded_chars": lambda v: f"{int(v)} percent-encoded characters (%20 style)",
    "long_digit_run": lambda v: "Long run of digits in the domain" if v else "No long digit run in the domain",
    "has_redirect_param": lambda v: "Contains a redirect to another address" if v else "No redirect parameter",
}

def rules(f):
    # Pakke (sure) red flags. Har rule ka (weight, reason). Weights ka sum = rule score.
    R = []
    if f["is_ip_host"]: R.append((0.6, "Uses a raw IP address instead of a domain name"))
    if f["brand_mismatch"]: R.append((0.5, "Uses a famous brand name, but the real domain is not the brand's own site"))
    if f["lookalike_domain"] == 1: R.append((0.6, "Domain is a misspelling of a famous site (typosquatting)"))
    if f["lookalike_domain"] == 2: R.append((0.45, "Domain name imitates a famous site"))
    if f["idn_homoglyph"]: R.append((0.5, "Domain uses look-alike (non-English) characters"))
    if f["tld_in_subdomain"]: R.append((0.4, "Fake '.com' / '.in' hidden inside the subdomain to look real"))
    if f["suspicious_ext"]: R.append((0.3, "Link points to a downloadable file (.exe, .apk, .zip ...)"))
    if f["domain_in_path"]: R.append((0.25, "Another web address is hidden inside the path"))
    if f["has_redirect_param"]: R.append((0.2, "Contains a redirect to another address"))
    if f["encoded_chars"] >= 5: R.append((0.15, "Many percent-encoded characters (hiding the real text)"))
    if f["has_at"]: R.append((0.4, "Contains '@', which can hide the real destination"))
    if f["punycode"]: R.append((0.4, "Uses punycode (look-alike characters)"))
    if f["is_shortener"]: R.append((0.35, "Link shortener hides the real destination"))
    if f["bad_tld"]: R.append((0.3, "Domain ending is often used for throwaway sites"))
    if f["keyword_count"] >= 2: R.append((0.25, "Many suspicious words (login, verify, bank, kyc ...)"))
    if not f["uses_https"] and f["keyword_count"] >= 1: R.append((0.2, "Login/account style link without HTTPS"))
    if f["num_hyphens"] >= 2: R.append((0.2, "Many hyphens in the domain"))
    if f["subdomain_depth"] >= 3: R.append((0.2, "Too many subdomains"))
    return R

def domain_age_days(url):
    try:
        import whois
        d = whois.whois(urlparse(normalize(url)).hostname).creation_date
        d = d[0] if isinstance(d, list) else d
        return (datetime.datetime.now() - d).days
    except Exception:
        return None

# ---------------------------------------------------------------- transaction data
TXN_NAMES = ["amount","hour","is_new_device","is_foreign","merchant_risk",
             "txns_last_hour","distance_from_home_km","account_age_days","amount_vs_avg"]
TXN_TEXT = {
    "amount": lambda v: f"Amount is {v:,.0f}",
    "hour": lambda v: f"Made at {int(v):02d}:00",
    "is_new_device": lambda v: "From a new device" if v else "From a known device",
    "is_foreign": lambda v: "Foreign transaction" if v else "Domestic transaction",
    "merchant_risk": lambda v: f"Merchant risk score {v:.2f}",
    "txns_last_hour": lambda v: f"{int(v)} transactions in the last hour (velocity)",
    "distance_from_home_km": lambda v: f"{v:.0f} km from the usual location",
    "account_age_days": lambda v: f"Account is {int(v)} days old",
    "amount_vs_avg": lambda v: f"Amount is {v:.1f}x the user's average",
}

def gen_txn(n=100000, rate=0.005, seed=7):
    r = np.random.default_rng(seed)
    amount = r.lognormal(4, 1, n); hour = r.integers(0, 24, n)
    nd = r.binomial(1, 0.08, n); fo = r.binomial(1, 0.05, n); mr = r.beta(2, 8, n)
    vel = r.poisson(0.5, n); dist = r.exponential(15, n); age = r.integers(1, 3000, n)
    ratio = amount / r.lognormal(4, 0.5, n); night = (hour < 5).astype(float)
    z = 1.5*nd + 1.8*fo + 3*mr + 0.6*vel + 0.01*dist + 0.8*night + 0.5*np.log(ratio+1e-6) - 0.0004*age
    sig = lambda v: 1/(1+np.exp(-v)); lo, hi = -25, 5
    for _ in range(50):
        mid = (lo+hi)/2
        if sig(z+mid).mean() > rate: hi = mid
        else: lo = mid
    y = (r.random(n) < sig(z+mid)).astype(int)
    return np.column_stack([amount, hour, nd, fo, mr, vel, dist, age, ratio]), y

def rnd(n): return "".join(random.choices(string.ascii_lowercase + string.digits, k=n))

# ---------------------------------------------------------------- URL training data
WORDS = ["shop","news","travel","food","tech","music","study","health","sports","photo","movie",
         "garden","books","games","design","cloud","market","learn","cricket","recipe","blog",
         "studio","campus","city","fresh","smart","green","blue","daily","world"]
GOOD_TLDS = ["com","in","org","net","edu","co.in","io","dev","ac.in","info"]
BAD_LIST = ["xyz","top","tk","click","country","work","icu","buzz","ml","ga"]

def gen_urls(n=3000):
    # Real dataset (data/urls.csv) nahi hai to ye banawati (synthetic) data use hoga.
    # Pehle wale se zyada variety: random legit sites + 7 tarah ke phishing patterns.
    random.seed(1)
    brands = list(BRANDS); trusted = sorted(TRUSTED)
    kws = ["login","verify","secure","update","kyc","account","confirm","bonus","signin","wallet"]
    path = lambda k: "/".join(random.choice(WORDS) for _ in range(k))
    rows = []
    for _ in range(n):
        # ---------- SAFE urls ----------
        d = random.choice(trusted)
        rows.append((f"https://{random.choice(['www.',''])}{d}/{path(random.randint(0,3))}", 0))
        if random.random() < 0.3: rows.append((f"https://{d}/login?next=/{rnd(6)}", 0))
        name = random.choice(WORDS) + random.choice(["", "-"]) + random.choice(WORDS)
        if random.random() < 0.2: name = random.choice(WORDS) + str(random.randint(1, 99))   # w3schools jaise naam
        sub = random.choice(["www.", "", "blog.", "docs.", "mail."])
        scheme = "https" if random.random() < 0.85 else "http"
        qs = f"?id={random.randint(1,9999)}" if random.random() < 0.3 else ""
        rows.append((f"{scheme}://{sub}{name}.{random.choice(GOOD_TLDS)}/{path(random.randint(0,3))}{qs}", 0))
        if random.random() < 0.1: rows.append((f"https://{name}.com/login", 0))
        if random.random() < 0.3: rows.append((f"https://{random.choice(['www.', ''])}{d}/download/{random.choice(WORDS)}.{random.choice(['zip','exe','pdf'])}", 0))
        if random.random() < 0.3: rows.append((f"https://{name}.com/search?q={random.choice(WORDS)}%20{random.choice(WORDS)}", 0))
        # ---------- PHISHING urls ----------
        b = random.choice(brands); k = random.choice(kws); k2 = random.choice(kws)
        bt = random.choice(BAD_LIST + ["com", "net", "info"]); s = random.choice(["http", "https"])
        t = random.randint(0, 6)
        if t == 0: u = f"{s}://{b}-{k}-{rnd(5)}.{bt}/{k}.php?id={rnd(8)}"
        elif t == 1: u = f"http://{random.randint(1,255)}.{random.randint(0,255)}.{random.randint(0,255)}.{random.randint(1,255)}/{k}/{rnd(6)}.html"
        elif t == 2: u = f"{s}://{b}.{k}.{rnd(7)}.{bt}/{rnd(12)}"
        elif t == 3: u = f"{s}://{b}.com@{rnd(8)}.{bt}/{k}"
        elif t == 4: u = f"{s}://{k}.{b}.com.{rnd(6)}-{k2}.{bt}/"
        elif t == 5: u = f"{s}://{b}{k}{rnd(3)}.{bt}/{k}"
        else: u = f"http://xn--{rnd(8)}-{b}.{bt}/{k}"
        rows.append((u, 1))
        e = random.randint(0, 4)        # naye patterns: file download, redirect, domain-in-path, fake .com, homoglyph
        if e == 0: rows.append((f"http://{rnd(8)}.{bt}/download/{rnd(5)}.{random.choice(['exe','apk','zip','scr'])}", 1))
        elif e == 1: rows.append((f"https://{rnd(7)}.{bt}/r?url=http://{b}.com/{k}&id={rnd(5)}", 1))
        elif e == 2: rows.append((f"http://{rnd(8)}.{bt}/www.{b}.com/{k}/{rnd(4)}", 1))
        elif e == 3: rows.append((f"https://www.{b}.com.{rnd(6)}.{bt}/{k}", 1))
        else: rows.append((f"https://{b.replace('a', chr(0x430)).replace('o', chr(0x43e))}.com/{k}", 1))
        if random.random() < 0.3:   # typosquatting: paypa1, g00gle ...
            rows.append((f"https://{b.replace('l','1').replace('o','0')}.{bt}/{k}", 1))
        if random.random() < 0.7:   # famous site ke naam ki galat spelling
            tl = random.choice([x for x in LABELS if len(x) >= 5])
            i = random.randrange(len(tl)); op = random.randint(0, 2)
            bad = (tl[:i] + tl[i] + tl[i:] if op == 0 else tl[:i] + tl[i+1:] if op == 1
                   else tl[:i] + random.choice(string.ascii_lowercase) + tl[i+1:])
            if bad != tl:
                rows.append((f"{random.choice(['http','https'])}://{bad}.{random.choice(['com','net','in'] + BAD_LIST)}/", 1))
    return pd.DataFrame(rows, columns=["url", "label"])

def load_url_dataset():
    if os.path.exists("data/urls.csv"):
        df = pd.read_csv("data/urls.csv")[["url", "label"]].dropna()
        bad = {"1", "1.0", "bad", "phishing", "malicious", "malware", "defacement"}
        df["label"] = df["label"].astype(str).str.lower().map(lambda v: 1 if v in bad else 0)
    else:
        df = gen_urls()
    return df.drop_duplicates("url")

# ---------------------------------------------------------------- ML
def pick_threshold(y, p, max_fpr=0.01):
    fpr, tpr, thr = roc_curve(y, p); ok = np.where(fpr <= max_fpr)[0]
    return float(min(thr[ok[-1]], 1.0)) if len(ok) else 0.5

def choose_thr(kind, y, p):
    # URL ke liye fixed 0.5 (stable). Transaction ke liye validation se pick.
    return 0.5 if kind == "url" else pick_threshold(y, p)

def evaluate(y, p, thr):
    pred = (p >= thr).astype(int); tn, fp, fn, tp = confusion_matrix(y, pred).ravel()
    return {"roc_auc": float(roc_auc_score(y, p)), "pr_auc": float(average_precision_score(y, p)),
            "threshold": float(thr), "precision": float(precision_score(y, pred, zero_division=0)),
            "recall": float(recall_score(y, pred)), "f1": float(f1_score(y, pred)),
            "false_positive_rate": float(fp / max(fp+tn, 1)),
            "confusion": {"tn": int(tn), "fp": int(fp), "fn": int(fn), "tp": int(tp)}}

def xgb(y, weighted=True):
    pos = max(int(np.sum(y)), 1); neg = len(y) - pos
    return XGBClassifier(n_estimators=300, max_depth=5, learning_rate=0.08, subsample=0.9,
                         colsample_bytree=0.9, eval_metric="aucpr", n_jobs=-1,
                         scale_pos_weight=(neg/pos) if weighted else 1.0)

def build(kind, X, y, names, version=1):
    Xtr, Xt, ytr, yt = train_test_split(X, y, test_size=0.4, stratify=y, random_state=42)
    Xva, Xte, yva, yte = train_test_split(Xt, yt, test_size=0.5, stratify=yt, random_state=42)
    cands = {
        "Logistic Regression": make_pipeline(StandardScaler(), LogisticRegression(max_iter=2000, class_weight="balanced")),
        "Random Forest": RandomForestClassifier(300, class_weight="balanced", n_jobs=-1, random_state=1),
        "XGBoost (no class weights)": xgb(ytr, weighted=False),
        "XGBoost": xgb(ytr, weighted=True),
    }
    comp = {}
    for n, m in cands.items():
        m.fit(Xtr, ytr)
        t = choose_thr(kind, yva, m.predict_proba(Xva)[:, 1])
        comp[n] = evaluate(yte, m.predict_proba(Xte)[:, 1], t)        # test set pe score
    model = cands["XGBoost"]
    np.savez(f"models/{kind}_data.npz", Xtr=Xtr, ytr=ytr, Xva=Xva, yva=yva, Xte=Xte, yte=yte)
    joblib.dump({"model": model, "thr": comp["XGBoost"]["threshold"], "names": names, "version": version,
                 "metrics": comp["XGBoost"], "comparison": comp, "feedback_used": 0}, f"models/{kind}.joblib")

def need_build(kind, version):
    # Model file nahi hai ya purane version ka hai to dobara train karo
    path = f"models/{kind}.joblib"
    return (not os.path.exists(path)) or joblib.load(path).get("version", 1) != version

if need_build("url", URL_VERSION):
    df = load_url_dataset()
    build("url", np.array([vector(u) for u in df.url], float), df.label.values.astype(int), URL_NAMES, URL_VERSION)
if need_build("txn", 1):
    X, y = gen_txn(); build("txn", X, y, TXN_NAMES, 1)

M = {}
def load(kind):
    b = joblib.load(f"models/{kind}.joblib"); b["explainer"] = shap.TreeExplainer(b["model"]); M[kind] = b
load("url"); load("txn")

# ---------------------------------------------------------------- storage
db = sqlite3.connect("checks.db", check_same_thread=False); lock = threading.Lock()
def q(sql, args=()):
    with lock:
        cur = db.execute(sql, args); db.commit(); return cur
q("""CREATE TABLE IF NOT EXISTS checks(id INTEGER PRIMARY KEY, kind TEXT, input TEXT, features TEXT,
     score REAL, verdict TEXT, reasons TEXT, ts REAL, feedback INTEGER)""")

def explain(kind, x, text):
    # Model ka score + SHAP se top 4 reasons
    b = M[kind]; x = np.array([x], float)
    p = float(b["model"].predict_proba(x)[0, 1])
    values = b["explainer"].shap_values(x)
    if isinstance(values, list):
        values = values[-1]  # Older SHAP versions return one array per class.
    if hasattr(values, "values"):
        values = values.values
    values = np.asarray(values)
    if values.ndim == 3:  # Newer SHAP versions include an output/class axis.
        sv = values[0, :, 1] if values.shape[-1] > 1 else values[0, :, 0]
    elif values.ndim == 2:
        sv = values[0]
    else:
        sv = values.reshape(-1)
    top = np.argsort(-np.abs(sv))[:4]
    reasons = [{"text": text[b["names"][i]](x[0][i]), "impact": round(float(sv[i]), 3),
                "effect": "raises risk" if sv[i] > 0 else "lowers risk"} for i in top]
    return p, reasons

def verdict_of(kind, p):
    thr = M[kind]["thr"]
    return (("Phishing" if kind == "url" else "Fraud") if p >= thr
            else "Suspicious" if p >= thr*0.5 else "Safe")

def save(kind, inp, feats, p, verdict, reasons):
    return q("INSERT INTO checks(kind,input,features,score,verdict,reasons,ts) VALUES(?,?,?,?,?,?,?)",
             (kind, inp, json.dumps([float(v) for v in feats]), p, verdict, json.dumps(reasons), time.time())).lastrowid

def retrain(kind):
    if kind not in ("url", "txn"): return {"error": f"Invalid model kind: {kind}"}
    with np.load(f"models/{kind}_data.npz") as d:
        Xtr, ytr, Xva, yva, Xte, yte = d["Xtr"], d["ytr"], d["Xva"], d["yva"], d["Xte"], d["yte"]
    rows = q("SELECT features, feedback FROM checks WHERE kind=? AND feedback IS NOT NULL", (kind,)).fetchall()
    n_feat = Xtr.shape[1]
    rows = [r for r in rows if len(json.loads(r[0])) == n_feat]     # purane format wali rows skip
    if len(rows) < 5: return {"error": "Need at least 5 feedback items first."}
    Xf = np.array([json.loads(r[0]) for r in rows], float); yf = np.array([r[1] for r in rows], int)
    X = np.vstack([Xtr, Xf]); y = np.concatenate([ytr, yf])
    w = np.concatenate([np.ones(len(ytr)), np.full(len(yf), 5.0)])    # corrections count 5x
    old = joblib.load(f"models/{kind}.joblib")
    m = xgb(y); m.fit(X, y, sample_weight=w)
    thr = choose_thr(kind, yva, m.predict_proba(Xva)[:, 1])
    met = evaluate(yte, m.predict_proba(Xte)[:, 1], thr)
    joblib.dump({**old, "model": m, "thr": thr, "metrics": met, "feedback_used": int(len(yf))}, f"models/{kind}.joblib")
    load(kind)
    return {"feedback_used": int(len(yf)), "before": old["metrics"], "after": met}

# ---------------------------------------------------------------- blocklist + live (deep) checks
def _key(u): return re.sub(r"^https?://", "", u.strip().lower()).rstrip("/")
BLOCKLIST = set()
if os.path.exists("data/blocklist.txt"):          # PhishTank / OpenPhish se download kiya URL list, ek line me ek URL/domain
    with open("data/blocklist.txt", encoding="utf-8") as _f:
        BLOCKLIST = {_key(l) for l in _f if l.strip()}

FEEDS = ["https://openphish.com/feed.txt",                      # free community phishing feed (no key)
         "https://raw.githubusercontent.com/Phishing-Database/Phishing.Database/master/phishing-links-NEW-today.txt"]

def load_feeds():
    for url in FEEDS:
        try:
            raw = urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "PhishGuard"}), timeout=20).read().decode("utf-8", "ignore")
            BLOCKLIST.update(_key(l) for l in raw.splitlines() if l.strip() and not l.startswith("#"))
            print(f"[feed] loaded {url} -> blocklist size {len(BLOCKLIST)}")
        except Exception as e:
            print(f"[feed] could not load {url}: {e}")
    key = os.getenv("URLHAUS_KEY")            # URLhaus free Auth-Key (auth.abuse.ch): keyless feeds retired (410 Gone)
    if key:
        try:
            req = urllib.request.Request("https://urlhaus-api.abuse.ch/v1/urls/recent/", headers={"User-Agent": "PhishGuard", "Auth-Key": key})
            data = json.load(urllib.request.urlopen(req, timeout=20))
            BLOCKLIST.update(_key(item["url"]) for item in data.get("urls", []) if item.get("url"))
            print(f"[feed] loaded urlhaus recent -> blocklist size {len(BLOCKLIST)}")
        except Exception as e:
            print(f"[feed] could not load urlhaus recent: {e}")

def _feed_loop():
    while True:                               # har 6 ghante me refresh
        load_feeds(); time.sleep(6 * 3600)

if os.getenv("FEEDS", "1") == "1":            # band karna ho: set FEEDS=0
    threading.Thread(target=_feed_loop, daemon=True).start()

def blocklisted(u, host):
    return _key(u) in BLOCKLIST or host in BLOCKLIST

def safe_browsing(u):
    # Google Safe Browsing (free API key chahiye): set GSB_API_KEY=xxxx. Key nahi hai to None.
    key = os.getenv("GSB_API_KEY")
    if not key: return None
    body = json.dumps({"client": {"clientId": "phishguard", "clientVersion": "1.0"},
                       "threatInfo": {"threatTypes": ["MALWARE", "SOCIAL_ENGINEERING", "UNWANTED_SOFTWARE"],
                                      "platformTypes": ["ANY_PLATFORM"], "threatEntryTypes": ["URL"],
                                      "threatEntries": [{"url": normalize(u)}]}}).encode()
    req = urllib.request.Request(f"https://safebrowsing.googleapis.com/v4/threatMatches:find?key={key}",
                                 body, {"Content-Type": "application/json"})
    try: return bool(json.load(urllib.request.urlopen(req, timeout=5)).get("matches"))
    except Exception: return None

def is_public_host(host):
    # SSRF safety: apne hi computer / private network ke address pe request na jaye
    try: return all(ipaddress.ip_address(a[4][0]).is_global for a in socket.getaddrinfo(host, None))
    except Exception: return False

class _Redir(urllib.request.HTTPRedirectHandler):
    def __init__(self): self.n = 0
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        self.n += 1
        if not is_public_host(urlparse(newurl).hostname or ""):
            raise urllib.error.URLError("redirect to a private address blocked")
        return super().redirect_request(req, fp, code, msg, headers, newurl)

class _Page(HTMLParser):
    # Page ka HTML padhke login-form, links, iframe, title nikalta hai
    def __init__(self):
        super().__init__(); self.title = ""; self._t = False; self.pw = 0; self.forms = []; self.links = []
        self.iframes = 0; self.noclick = False; self.refresh = False
    def handle_starttag(self, tag, attrs):
        a = {k: (v or "") for k, v in attrs}
        if tag == "title": self._t = True
        elif tag == "input" and a.get("type", "").lower() == "password": self.pw += 1
        elif tag == "form": self.forms.append(a.get("action", ""))
        elif tag == "a": self.links.append(a.get("href", ""))
        elif tag == "iframe": self.iframes += 1
        elif tag == "meta" and a.get("http-equiv", "").lower() == "refresh": self.refresh = True
        if "false" in a.get("oncontextmenu", "").lower(): self.noclick = True
    def handle_endtag(self, tag):
        if tag == "title": self._t = False
    def handle_data(self, d):
        if self._t: self.title += d

def deep_checks(u):
    # LIVE checks: DNS, SSL, WHOIS, redirects, page content. Slow hai, isliye sirf "Deep scan" pe chalta hai.
    hits = []; nu = normalize(u); p = urlparse(nu); host = (p.hostname or "").lower()
    try: socket.getaddrinfo(host, None)
    except Exception: return [(0.3, "Domain does not exist in DNS (dead or fake site)")]
    if not is_public_host(host): return []
    if p.scheme == "https":                                           # SSL certificate
        try:
            with socket.create_connection((host, p.port or 443), timeout=4) as s0:
                with ssl.create_default_context().wrap_socket(s0, server_hostname=host) as ss:
                    cert = ss.getpeercert()
            age = (time.time() - ssl.cert_time_to_seconds(cert["notBefore"])) / 86400
            if age < 30: hits.append((0.25, f"SSL certificate was issued only {int(age)} days ago"))
        except ssl.SSLCertVerificationError:
            hits.append((0.4, "SSL certificate is invalid or does not match the domain"))
        except Exception:
            pass
    age = domain_age_rdap(host)                                       # RDAP (free, no key)
    if age is None: age = domain_age_days(u)                          # fallback: WHOIS (python-whois)
    if age is not None and age < 30: hits.append((0.35, f"Domain registered only {age} days ago"))
    elif age is not None and age < 90: hits.append((0.2, f"Domain registered only {age} days ago"))
    try:                                                              # redirects + page content
        h = _Redir(); resp = urllib.request.build_opener(h).open(
            urllib.request.Request(nu, headers={"User-Agent": "Mozilla/5.0 PhishGuard"}), timeout=6)
        final = resp.geturl(); fh = (urlparse(final).hostname or "").lower()
        html = resp.read(200000).decode("utf-8", "ignore")
        if h.n >= 3: hits.append((0.25, f"Redirects {h.n} times before the final page"))
        if registered_domain(fh) != registered_domain(host):
            hits.append((0.2, f"Redirects to a different domain ({fh})"))
        pg = _Page(); pg.feed(html); me = registered_domain(fh)
        if pg.pw: hits.append((0.15, "Page asks for a password"))
        if pg.pw and urlparse(final).scheme != "https": hits.append((0.3, "Password box on a page without HTTPS"))
        for act in pg.forms:                                          # form data kisi aur site ko ja raha hai?
            ah = (urlparse(act).hostname or "").lower() if act.startswith("http") else ""
            if ah and registered_domain(ah) != me:
                hits.append((0.4, f"Form sends data to a different website ({ah})")); break
        if len(pg.links) >= 5:
            ext = sum(1 for l in pg.links if l.startswith("http") and registered_domain((urlparse(l).hostname or "")) != me)
            dead = sum(1 for l in pg.links if l.strip() in ("", "#") or l.lower().startswith("javascript"))
            if ext / len(pg.links) > 0.8: hits.append((0.2, "Almost all links go to other websites"))
            if dead / len(pg.links) > 0.6: hits.append((0.2, "Most links go nowhere (fake page)"))
        if pg.iframes: hits.append((0.15, "Page contains hidden/embedded frames"))
        if pg.noclick: hits.append((0.15, "Right-click is disabled (to hide the page source)"))
        if pg.refresh: hits.append((0.1, "Page auto-redirects using meta refresh"))
        if len(re.findall(r"eval\(|atob\(|unescape\(|fromCharCode", html)) >= 2:
            hits.append((0.2, "Page uses obfuscated JavaScript"))
        for b, official in BRANDS.items():                            # title me brand, domain kisi aur ka
            if re.search(rf"\b{b}\b", pg.title.lower()) and me not in official:
                hits.append((0.4, f"Page title mentions '{b}' but the site is not {b}'s")); break
    except Exception:
        pass
    return hits

def _get_json(req, timeout=7):
    return json.load(urllib.request.urlopen(req, timeout=timeout))

def virustotal(u):
    # VirusTotal free key (4 req/min). Set VT_API_KEY=xxxx. Returns (malicious, suspicious) ya None.
    key = os.getenv("VT_API_KEY")
    if not key: return None
    uid = base64.urlsafe_b64encode(normalize(u).encode()).decode().strip("=")
    try:
        st = _get_json(urllib.request.Request(f"https://www.virustotal.com/api/v3/urls/{uid}", headers={"x-apikey": key}))["data"]["attributes"]["last_analysis_stats"]
        return st.get("malicious", 0), st.get("suspicious", 0)
    except Exception:
        return None                           # 404 = VirusTotal ne ye URL kabhi scan nahi kiya

def urlhaus(u):
    # URLhaus free Auth-Key (auth.abuse.ch). Set URLHAUS_KEY=xxxx
    key = os.getenv("URLHAUS_KEY")
    if not key: return False
    try:
        req = urllib.request.Request("https://urlhaus-api.abuse.ch/v1/url/", urlencode({"url": normalize(u)}).encode(), {"Auth-Key": key})
        return _get_json(req).get("query_status") == "ok"
    except Exception:
        return False

def api_reputation(u):
    hits = []
    if safe_browsing(u) is True: hits.append((0.99, "Google Safe Browsing flags this link as dangerous"))
    vt = virustotal(u)
    if vt:
        mal, sus = vt
        if mal >= 3: hits.append((0.95, f"VirusTotal: {mal} security engines flag this link as malicious"))
        elif mal >= 1: hits.append((0.5, f"VirusTotal: {mal} security engine flags this link"))
        elif sus >= 2: hits.append((0.3, f"VirusTotal: {sus} engines call this link suspicious"))
    if urlhaus(u): hits.append((0.99, "URLhaus lists this link as malware"))
    return hits

def domain_age_rdap(host):
    # RDAP = WHOIS ka free, bina-key wala naya version. Domain kitne din purana hai.
    try:
        data = _get_json(urllib.request.Request(f"https://rdap.org/domain/{registered_domain(host)}",
                                                headers={"Accept": "application/json", "User-Agent": "PhishGuard"}))
        for ev in data.get("events", []):
            if ev.get("eventAction") == "registration":
                dt = datetime.datetime.fromisoformat(ev["eventDate"].replace("Z", "+00:00"))
                return (datetime.datetime.now(datetime.timezone.utc) - dt).days
    except Exception:
        pass
    return None

# ---------------------------------------------------------------- phone numbers
SCAM_NUMBERS = set()
if os.path.exists("data/scam_numbers.txt"):      # apni list: ek line me ek number (reported scam numbers)
    with open("data/scam_numbers.txt", encoding="utf-8") as _f:
        SCAM_NUMBERS = {re.sub(r"\D", "", l)[-10:] for l in _f if re.sub(r"\D", "", l)}

def looks_like_phone(s):
    t = s.strip()
    return bool(re.fullmatch(r"\+?[\d\s\-()]{7,22}", t)) and 7 <= len(re.sub(r"\D", "", t)) <= 15

HELPLINES = {"100": "Police (India)", "101": "Fire (India)", "102": "Ambulance (India)", "108": "Emergency ambulance (India)",
             "112": "All-in-one emergency number (India)", "1091": "Women helpline (India)", "1098": "Childline (India)",
             "1930": "National cybercrime helpline (India)", "1909": "TRAI do-not-disturb / complaint (India)",
             "181": "Women helpline (many states, India)", "911": "Emergency (USA / Canada)", "999": "Emergency (UK)",
             "000": "Emergency (Australia)"}

def phone_from_link(u):
    # tel:+91..., sms:..., wa.me/91..., whatsapp.com/send?phone=... se number nikalo
    m = re.match(r"^(?:tel|sms|smsto|callto):\s*([+\d\s\-()]{4,25})", u.strip(), re.I)
    if m: return m.group(1).strip()
    m = re.search(r"(?:wa\.me/|whatsapp\.com/send\?phone=)\+?(\d{7,15})", u, re.I)
    return "+" + m.group(1) if m else None

def is_local_host(host):
    if not host: return False
    if host == "localhost" or host.endswith((".localhost", ".local", ".lan", ".internal", ".home.arpa")): return True
    try: return not ipaddress.ip_address(host).is_global      # 127.x, 10.x, 192.168.x, 172.16-31.x, 169.254.x, 0.0.0.0, ::1
    except ValueError: return False

def local_result(u, host):
    reasons = [
        {"text": "This is a local / private address (your own computer or home/office network), not a public website", "impact": 0, "effect": "lowers risk"},
        {"text": "It cannot be checked on the internet. It is fine only if YOU are running it (like this app on localhost)", "impact": 0, "effect": "lowers risk"},
        {"text": "If this link came in an email / SMS / chat from someone else, treat it as suspicious: attackers use local addresses to target routers and devices", "impact": 0.1, "effect": "raises risk"}]
    return {"id": save("local", u, [], 0.1, "Local", reasons), "url": u, "score": 0.1, "verdict": "Local", "reasons": reasons}

PHONE_TYPES = {"MOBILE": "mobile", "FIXED_LINE": "landline", "FIXED_LINE_OR_MOBILE": "mobile/landline",
               "TOLL_FREE": "toll-free", "PREMIUM_RATE": "premium-rate", "SHARED_COST": "shared-cost",
               "VOIP": "internet (VoIP)", "PERSONAL_NUMBER": "personal", "PAGER": "pager", "UAN": "company",
               "VOICEMAIL": "voicemail", "UNKNOWN": "unknown-type"}

def has_run(d, n=6):
    # kya digits me n ya zyada lagatar badhte/ghatte digits hain (123456 / 987654)?
    for i in range(len(d) - n + 1):
        seg = [int(c) for c in d[i:i + n]]
        if all(b - a == 1 for a, b in zip(seg, seg[1:])) or all(a - b == 1 for a, b in zip(seg, seg[1:])):
            return True
    return False

def check_phone(raw, deep=False):
    # Phone number ki risk. Sach ye hai: sirf number dekhke 100% nahi bataya ja sakta ki scammer hai ya nahi.
    # Hum wahi pakadte hain jo number se pata chal sakta hai (fake format, premium, VoIP, scam list).
    raw = raw.strip(); region = os.getenv("DEFAULT_REGION", "IN"); hits = []; info = []; valid = False; e164 = ""; nat = ""; rc = ""
    digits = re.sub(r"\D", "", raw)
    if digits[-10:] in SCAM_NUMBERS and len(digits) >= 7:
        hits.append((0.99, "Number is in the scam-number list"))
    if phonenumbers is None:                                  # library nahi hai to bas basic check
        if len(set(digits)) <= 2: hits.append((0.3, "Digits look fake (repeating pattern)"))
        info.append("Install 'phonenumbers' for full phone checks (pip install phonenumbers)")
    else:
        try:
            num = phonenumbers.parse(raw, region)
        except phonenumbers.NumberParseException:
            num = None; hits.append((0.5, "Cannot be read as a phone number"))
        if num:
            e164 = phonenumbers.format_number(num, phonenumbers.PhoneNumberFormat.E164)
            if not phonenumbers.is_possible_number(num):
                hits.append((0.5, "Wrong length for a phone number"))
            elif not phonenumbers.is_valid_number(num):
                hits.append((0.4, "Not a valid number (fake or wrong digits)"))
            else:
                valid = True
                tname = {v: k for k, v in vars(PT).items() if isinstance(v, int)}.get(phonenumbers.number_type(num), "UNKNOWN")
                if tname == "PREMIUM_RATE": hits.append((0.5, "Premium-rate number (calling or texting costs money)"))
                elif tname == "VOIP": hits.append((0.3, "Internet (VoIP) number: easy to get, often used by scammers"))
                elif tname == "SHARED_COST": hits.append((0.2, "Shared-cost number"))
                where = geocoder.description_for_number(num, "en"); cr = carrier.name_for_number(num, "en")
                info.append(f"Valid {PHONE_TYPES.get(tname, 'phone')} number" + (f" from {where}" if where else "") + (f", carrier {cr}" if cr else ""))
            nat = str(num.national_number)
            if len(nat) >= 7 and len(set(nat)) <= 2: hits.append((0.3, "Digits look fake (repeating pattern)"))
            elif has_run(nat): hits.append((0.3, "Digits are in a simple sequence (like 123456)"))
            if num.country_code == 91 and nat.startswith("140"):
                hits.append((0.4, "140-series number: telemarketing / promotional calls"))
            rc = phonenumbers.region_code_for_number(num)
            if rc and rc != region: hits.append((0.15, f"International number ({rc}): beware of missed-call and prize scams"))
    vk = os.getenv("VERIPHONE_KEY")                           # free key: veriphone.io (1000 lookups/month)
    if deep and vk and e164:
        try:
            d = _get_json(urllib.request.Request(f"https://api.veriphone.io/v2/verify?phone={quote(e164)}&key={vk}"))
            if d.get("phone_valid") is False: hits.append((0.4, "Phone lookup API says this number is not valid"))
            elif d.get("carrier"): info.append(f"Phone lookup API: carrier {d['carrier']}")
        except Exception:
            pass
    hits.sort(key=lambda h: -h[0])
    p = min(sum(w for w, _ in hits), 0.99)
    reasons = [{"text": t, "impact": w, "effect": "raises risk"} for w, t in hits]
    reasons += [{"text": t, "impact": 0, "effect": "lowers risk"} for t in info]
    if not hits:
        reasons.append({"text": "No scam signals in the number itself. That does NOT prove it is safe (a number alone cannot show that): check the reports below and never share OTP / PIN / card details",
                        "impact": 0, "effect": "lowers risk"})
    verdict = verdict_of("url", p)
    if not hits and valid: p = 0.1; verdict = "Unverified"       # sach: sirf number se "Safe" nahi bol sakte
    lookup = [("Google: scam reports", "https://www.google.com/search?q=" + quote(f'"{e164 or digits}" scam OR spam OR fraud'))]
    if rc and nat: lookup.append(("Truecaller", f"https://www.truecaller.com/search/{rc.lower()}/{nat}"))
    return {"id": save("phone", raw, [], p, verdict, reasons), "url": raw, "score": round(p, 4),
            "verdict": verdict, "reasons": reasons[:8], "valid": valid, "lookup": lookup}

URGENT = ["urgent", "immediately", "within 24 hours", "act now", "last warning", "final notice", "suspended",
          "blocked", "verify your", "confirm your", "click here", "limited time", "expire", "unusual activity",
          "unauthorized", "dear customer", "dear user", "kindly", "lottery", "prize", "reward", "claim",
          "refund", "kyc", "update your", "deactivated", "legal action"]
SECRETS = ["otp", "password", "pin", "cvv", "card number", "aadhaar", "pan card", "net banking"]

# ---------------------------------------------------------------- API
app = FastAPI(title="PhishGuard")
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])

class UrlReq(BaseModel): urls: list[str]; deep: bool = False
class TextReq(BaseModel): text: str; deep: bool = False
class TxnReq(BaseModel):
    amount: float; hour: int; is_new_device: int; is_foreign: int; merchant_risk: float
    txns_last_hour: int; distance_from_home_km: float; account_age_days: int; amount_vs_avg: float
class FbReq(BaseModel): id: int; label: int
class RtReq(BaseModel): kind: str

def check_one(u, deep=False):
    u = u.strip()
    if not u: return None
    if re.fullmatch(r"\+?\d{1,6}", u) and u.lstrip("+") in HELPLINES:     # 112 / 100 / 1930 jaise official helpline
        reasons = [{"text": "Known official helpline: " + HELPLINES[u.lstrip("+")], "impact": 0, "effect": "lowers risk"},
                   {"text": "Scammers can fake the caller ID of a call, so never share OTP / PIN / card details on a call", "impact": 0, "effect": "lowers risk"}]
        return {"id": save("phone", u, [], 0.0, "Safe", reasons), "url": u, "score": 0.0, "verdict": "Safe", "reasons": reasons, "valid": True}
    if re.fullmatch(r"\+?\d{1,6}", u):                        # 1-6 digit: phone bhi nahi, URL bhi nahi
        reasons = [{"text": "Too short for a phone number. If this is an SMS short code, check the sender name instead; never share OTPs", "impact": 0.25, "effect": "raises risk"}]
        return {"id": save("phone", u, [], 0.25, "Suspicious", reasons), "url": u, "score": 0.25, "verdict": "Suspicious", "reasons": reasons, "valid": False}
    ph = phone_from_link(u)                                 # tel:+91... / wa.me/91...
    if ph: return check_phone(ph, deep)
    if looks_like_phone(u): return check_phone(u, deep)     # number ko URL na samjho
    try: host0 = (urlparse(normalize(u)).hostname or "").lower()
    except ValueError: host0 = ""
    if is_local_host(host0): return local_result(u, host0)  # localhost / private IP
    try:
        host = (urlparse(normalize(u)).hostname or "").lower(); f = extract(u)
    except ValueError:
        return None                                    # bahut kharab URL
    x = [f[n] for n in URL_NAMES]
    p, reasons = explain("url", x, URL_TEXT)           # 1) ML score
    hits = rules(f)                                    # 2) rules
    trusted = is_trusted(host) and host.isascii() and "xn--" not in host and not (f["has_at"] or f["is_ip_host"])
    listed = blocklisted(u, host)                      # 3) blocklist (OpenPhish + URLhaus feed + apni file)
    if deep and not trusted and not listed:
        hits += api_reputation(u) + deep_checks(u)     # 4) free APIs + live checks
    hits.sort(key=lambda h: -h[0])
    rule_p = min(sum(w for w, _ in hits), 0.99)
    if listed:
        p = 0.99
        reasons.insert(0, {"text": "Listed in a phishing blocklist", "impact": 1, "effect": "raises risk"})
    elif trusted:                                      # famous safe site
        p = min(p, 0.15)
        reasons.insert(0, {"text": "Domain is on the trusted list", "impact": 0, "effect": "lowers risk"})
    else:                                              # ML aur rules me se jo zyada risky bole
        if not hits: p = min(p, 0.49)                  # koi red flag nahi -> sirf ML akele "Phishing" nahi bolega
        p = max(p, rule_p)
        reasons = [{"text": t, "impact": w, "effect": "raises risk"} for w, t in hits] + reasons
    reasons = reasons[:8]
    verdict = verdict_of("url", p)
    return {"id": save("url", u, x, p, verdict, reasons), "url": u,
            "score": round(p, 4), "verdict": verdict, "reasons": reasons}

@app.post("/api/check")
def check(req: UrlReq):
    return [r for r in (check_one(u, req.deep) for u in req.urls) if r]

@app.post("/api/text")
def scan_text(r: TextReq):
    # SMS / email text ka NLP-style scoring + usme jo links hain unko bhi check karta hai
    t = r.text; low = t.lower(); hits = []
    found = [k for k in URGENT if k in low]
    if found: hits.append((min(0.08 * len(found), 0.4), "Pressure / scam words: " + ", ".join(found[:5])))
    sec = [k for k in SECRETS if re.search(rf"\b{k}\b", low)]
    if sec: hits.append((0.3, "Asks for secret details: " + ", ".join(sec)))
    if any(k in low for k in ["suspended", "blocked", "deactivated", "legal action", "arrest"]):
        hits.append((0.2, "Threatens you (account blocked / legal action)"))
    if any(k in low for k in ["won", "lottery", "prize", "cashback", "reward"]):
        hits.append((0.15, "Promises a prize or reward"))
    letters = [c for c in t if c.isalpha()]
    if len(letters) > 20 and sum(c.isupper() for c in letters) / len(letters) > 0.3:
        hits.append((0.1, "Too many CAPITAL letters"))
    if t.count("!") >= 3: hits.append((0.1, "Too many exclamation marks"))
    urls = [x.rstrip(".,)!") for x in re.findall(r"(?:https?://|www\.)\S+", t)][:10]
    links = [c for c in (check_one(x, r.deep) for x in urls) if c]
    phones = [m.strip() for m in re.findall(r"\+?\d[\d\s\-()]{8,}\d", t)
              if not re.search(r"\d{4}-\d{2}-\d{2}|\d{1,2}/\d{1,2}/\d{2,4}", m)][:5]
    links += [c for c in (check_phone(m, r.deep) for m in phones) if c["valid"]]    # sirf valid numbers (date/amount na pakde)
    if any(c["verdict"] == "Local" for c in links):
        hits.append((0.35, "Message contains a link to a local / private address (very unusual, suspicious)"))
    hits.sort(key=lambda h: -h[0])
    text_p = min(sum(w for w, _ in hits), 0.9)
    url_p = max([c["score"] for c in links], default=0.0)
    score = min(max(text_p, url_p) + (0.15 if text_p >= 0.3 and url_p >= 0.25 else 0), 0.99)
    reasons = [{"text": x, "impact": w, "effect": "raises risk"} for w, x in hits]
    if url_p >= 0.25: reasons.append({"text": "The message contains a risky link", "impact": url_p, "effect": "raises risk"})
    verdict = "Phishing" if score >= 0.5 else "Suspicious" if score >= 0.25 else "Safe"
    return {"verdict": verdict, "score": round(score, 4), "reasons": reasons, "links": links}

@app.post("/api/txn")
def txn(t: TxnReq):
    x = [getattr(t, n) for n in TXN_NAMES]
    p, reasons = explain("txn", x, TXN_TEXT); verdict = verdict_of("txn", p)
    return {"id": save("txn", json.dumps(t.model_dump()), x, p, verdict, reasons), "url": "transaction",
            "score": round(p, 4), "verdict": verdict, "reasons": reasons}

PDF_FLAGS = {"Contains JavaScript": "/JS", "Opens an action automatically": "/OpenAction",
             "Launches another program": "/Launch", "Has an embedded file": "/EmbeddedFile"}

@app.post("/api/pdf")
async def scan_pdf(file: UploadFile = File(...)):
    data = await file.read(); raw = data.decode("latin-1")
    flags = [n for n, tag in PDF_FLAGS.items() if tag in raw]
    urls = set(re.findall(r"https?://[^\s)>\]\"'\\]+", raw))
    try:
        from pypdf import PdfReader
        for page in PdfReader(io.BytesIO(data)).pages:
            urls |= set(re.findall(r"https?://[^\s)>\]\"']+", page.extract_text() or ""))
            for a in (page.get("/Annots") or []):
                act = a.get_object().get("/A")
                if hasattr(act, "get_object"): act = act.get_object()
                uri = act.get("/URI") if isinstance(act, dict) else None
                if uri: urls.add(str(uri))
    except Exception:
        flags.append("PDF could not be fully parsed")
    results = check(UrlReq(urls=list(urls)[:50])) if urls else []
    rank = {"Safe": 0, "Unverified": 0, "Local": 1, "Suspicious": 1, "Phishing": 2}
    worst = max((r["verdict"] for r in results), key=lambda v: rank.get(v, 0), default="Safe")
    if flags and worst == "Safe": worst = "Suspicious"
    return {"verdict": worst, "pdf_warnings": flags, "links": results}

@app.post("/api/feedback")
def feedback(f: FbReq):
    q("UPDATE checks SET feedback=? WHERE id=?", (f.label, f.id)); return {"ok": True}

@app.post("/api/retrain")
def do_retrain(r: RtReq): return retrain(r.kind)

@app.get("/api/recent")
def recent(n: int = 25):
    rows = q("SELECT id,kind,input,score,verdict,reasons,ts,feedback FROM checks ORDER BY id DESC LIMIT ?", (n,)).fetchall()
    return [dict(id=r[0], kind=r[1], input=r[2], score=round(r[3], 3), verdict=r[4],
                 reasons=json.loads(r[5]), ts=r[6], feedback=r[7]) for r in rows]

@app.get("/api/stats")
def stats():
    c = q("SELECT kind, verdict, COUNT(*) FROM checks GROUP BY kind, verdict").fetchall()
    return {"counts": [{"kind": a, "verdict": b, "n": n} for a, b, n in c],
            "metrics": {k: M[k]["metrics"] for k in M},
            "comparison": {k: M[k]["comparison"] for k in M},
            "feedback_used": {k: M[k]["feedback_used"] for k in M}}

# ---------------------------------------------------------------- dashboard page
ASSETS_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "assets")
os.makedirs(ASSETS_DIR, exist_ok=True)
app.mount("/assets", StaticFiles(directory=ASSETS_DIR), name="assets")

@app.get("/", response_class=HTMLResponse)
def index():
    ui_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "index.html")
    with open(ui_path, encoding="utf-8") as f:
        return f.read()

if __name__ == "__main__":
    uvicorn.run(app, host="127.0.0.1", port=8000)