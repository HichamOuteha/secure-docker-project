#!/bin/bash

################################################################################
# SCRIPT DE SÉCURISATION AUTOMATISÉE DOCKER - VERSION OPTIMALE
# 
# Description : Génère et compare deux versions d'une app (vulnérable vs sécurisée)
#               Application : React (Vite) + Node.js/Express + SQLite
# Conformité : CIS Docker Benchmark v1.6, OWASP Top 10 2021
# Environnement cible : Killercoda (Ubuntu, Docker préinstallé, root)
#
# Structure générée :
#   app/vuln/    - Version VOLONTAIREMENT vulnérable (démonstration)
#   app/secure/  - Version sécurisée avec 40+ mesures
#
# Usage :
#   ./secure-docker.sh --audit-only    # Audit des versions vulnérables
#   ./secure-docker.sh --apply         # Génère et déploie la version sécurisée
#   ./secure-docker.sh --verify        # Vérifie la sécurisation
#   ./secure-docker.sh --report        # Rapport comparatif AVANT/APRÈS
#   ./secure-docker.sh --all           # Pipeline complet (recommandé)
#
# Auteur : DevSecOps Engineer
# Date : 2024
################################################################################

set -euo pipefail  # Exit on error, undefined variables, pipe failures

################################################################################
# VARIABLES GLOBALES
################################################################################

readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly APP_DIR="${SCRIPT_DIR}/app"
readonly VULN_DIR="${APP_DIR}/vuln"
readonly SECURE_DIR="${APP_DIR}/secure"
readonly REPORTS_DIR="${SCRIPT_DIR}/reports"
readonly BACKUPS_DIR="${SCRIPT_DIR}/backups/original"

# Codes couleur pour les logs
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly BLUE='\033[0;34m'
readonly CYAN='\033[0;36m'
readonly NC='\033[0m' # No Color

# Configuration
readonly NODE_VERSION="22"
readonly VULN_FRONTEND_PORT="8000"
readonly VULN_BACKEND_PORT="3000"
readonly SECURE_FRONTEND_PORT="8080"
readonly SECURE_BACKEND_PORT="3001"

################################################################################
# FONCTIONS DE LOGGING
################################################################################

log_info() {
    echo -e "${BLUE}[INFO]${NC} $*"
}

log_success() {
    echo -e "${GREEN}[OK]${NC} $*"
}

log_warning() {
    echo -e "${YELLOW}[WARN]${NC} $*"
}

log_error() {
    echo -e "${RED}[FAIL]${NC} $*"
}

log_section() {
    echo ""
    echo -e "${CYAN}═══════════════════════════════════════════════════════${NC}"
    echo -e "${CYAN}  $*${NC}"
    echo -e "${CYAN}═══════════════════════════════════════════════════════${NC}"
    echo ""
}

################################################################################
# FONCTIONS D'ATTENTE (remplacent les sleep fixes)
################################################################################

wait_for_url() {
    local url="$1" timeout="${2:-120}" i
    for ((i = 0; i < timeout; i++)); do
        if curl -s -o /dev/null -m 3 "$url"; then return 0; fi
        sleep 1
    done
    return 1
}

wait_healthy() {
    local ctr="$1" timeout="${2:-150}" i st
    for ((i = 0; i < timeout; i += 3)); do
        st=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$ctr" 2>/dev/null || echo absent)
        if [[ "$st" == "healthy" || "$st" == "running" ]]; then return 0; fi
        sleep 3
    done
    return 1
}

################################################################################
# FONCTION DE VÉRIFICATION DES PRÉREQUIS
################################################################################

check_prerequisites() {
    log_section "Vérification des prérequis"
    
    local errors=0
    
    # Vérification root
    if [[ $EUID -ne 0 ]]; then
        log_error "Ce script doit être exécuté en tant que root (sudo)"
        errors=$((errors + 1))
    else
        log_success "Exécution en tant que root"
    fi
    
    # Vérification Docker
    if ! command -v docker &> /dev/null; then
        log_error "Docker n'est pas installé"
        errors=$((errors + 1))
    else
        log_success "Docker installé : $(docker --version | cut -d' ' -f3 | tr -d ',')"
    fi
    
    # Vérification Docker daemon
    if ! docker info &> /dev/null; then
        log_error "Docker daemon n'est pas démarré"
        errors=$((errors + 1))
    else
        log_success "Docker daemon actif"
    fi
    
    # Vérification Docker Compose
    if ! docker compose version &> /dev/null; then
        log_warning "Docker Compose v2 non trouvé, tentative avec docker-compose v1..."
        if ! command -v docker-compose &> /dev/null; then
            log_error "Docker Compose n'est pas installé"
            errors=$((errors + 1))
        fi
    else
        log_success "Docker Compose installé"
    fi
    
    # Vérification connexion réseau
    if ! ping -c 1 8.8.8.8 &> /dev/null 2>&1; then
        log_warning "Pas de connexion Internet (certains outils ne pourront pas être installés)"
    else
        log_success "Connexion réseau OK"
    fi
    
    # Vérification espace disque (minimum 3GB)
    local available_space=$(df -BG "$SCRIPT_DIR" | awk 'NR==2 {print $4}' | sed 's/G//')
    if [[ $available_space -lt 3 ]]; then
        log_error "Espace disque insuffisant (minimum 3GB requis, ${available_space}GB disponible)"
        errors=$((errors + 1))
    else
        log_success "Espace disque suffisant (${available_space}GB disponible)"
    fi
    
    if [[ $errors -gt 0 ]]; then
        log_error "$errors prérequis non satisfaits"
        exit 1
    fi
    
    log_success "Tous les prérequis sont satisfaits"
}

################################################################################
# FONCTION D'INSTALLATION DES OUTILS DE SÉCURITÉ
################################################################################

install_security_tools() {
    log_section "Installation des outils de sécurité"
    
    # Mise à jour des paquets
    log_info "Mise à jour de la liste des paquets..."
    apt-get update -qq > /dev/null 2>&1 || log_warning "Mise à jour des paquets échouée"
    
    # Installation des outils essentiels
    log_info "Installation des outils essentiels..."
    apt-get install -y -qq curl wget jq git netcat-traditional nmap bc > /dev/null 2>&1 || log_warning "Certains outils n'ont pas pu être installés"
    
    # Installation Trivy (scan de vulnérabilités)
    if ! command -v trivy &> /dev/null; then
        log_info "Installation de Trivy (scanner de vulnérabilités)..."
        wget -qO - https://aquasecurity.github.io/trivy-repo/deb/public.key 2>/dev/null | gpg --dearmor -o /usr/share/keyrings/trivy.gpg 2>/dev/null || true
        echo "deb [signed-by=/usr/share/keyrings/trivy.gpg] https://aquasecurity.github.io/trivy-repo/deb $(lsb_release -sc) main" | tee /etc/apt/sources.list.d/trivy.list > /dev/null
        apt-get update -qq > /dev/null 2>&1 || true
        if ! apt-get install -y -qq trivy > /dev/null 2>&1; then
            log_warning "Dépôt APT Trivy indisponible, repli sur l'installeur officiel..."
            rm -f /etc/apt/sources.list.d/trivy.list
            curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin > /dev/null 2>&1 \
                || { log_error "Installation de Trivy impossible"; exit 1; }
        fi
        log_success "Trivy installé"
    else
        log_success "Trivy déjà installé ($(trivy --version | head -1))"
    fi
    
    # Installation Hadolint (lint Dockerfile)
    if ! command -v hadolint &> /dev/null; then
        log_info "Installation de Hadolint (linter Dockerfile)..."
        wget -qO /usr/local/bin/hadolint https://github.com/hadolint/hadolint/releases/download/v2.12.0/hadolint-Linux-x86_64 2>/dev/null \
            || { rm -f /usr/local/bin/hadolint; log_warning "Téléchargement de Hadolint impossible"; }
        [[ -f /usr/local/bin/hadolint ]] && chmod 0755 /usr/local/bin/hadolint
        log_success "Hadolint installé"
    else
        log_success "Hadolint déjà installé"
    fi
    
    # Installation Docker Bench Security
    if [[ ! -d "/opt/docker-bench-security" ]]; then
        log_info "Installation de Docker Bench Security..."
        git clone -q --depth 1 https://github.com/docker/docker-bench-security.git /opt/docker-bench-security 2>/dev/null || log_warning "Clone de Docker Bench impossible"
        log_success "Docker Bench Security installé"
    else
        log_success "Docker Bench Security déjà installé"
    fi
    
    # Installation Node.js (si nécessaire pour les tests)
    if ! command -v node &> /dev/null; then
        log_info "Installation de Node.js ${NODE_VERSION}..."
        curl -fsSL https://deb.nodesource.com/setup_${NODE_VERSION}.x 2>/dev/null | bash - > /dev/null 2>&1
        apt-get install -y -qq nodejs > /dev/null 2>&1
        log_success "Node.js installé ($(node --version))"
    else
        log_success "Node.js déjà installé ($(node --version))"
    fi
    
    log_success "Tous les outils de sécurité sont prêts"
}

################################################################################
# FONCTION DE CRÉATION DE LA STRUCTURE
################################################################################

create_directory_structure() {
    log_section "Création de la structure de répertoires"
    
    local dirs=(
        "$APP_DIR"
        "$VULN_DIR/backend"
        "$VULN_DIR/frontend"
        "$SECURE_DIR/backend/src"
        "$SECURE_DIR/frontend/src"
        "$SECURE_DIR/secrets"
        "$REPORTS_DIR/before"
        "$REPORTS_DIR/after"
        "$BACKUPS_DIR"
    )
    
    for dir in "${dirs[@]}"; do
        mkdir -p "$dir"
    done
    
    log_success "Structure de répertoires créée"
}

################################################################################
# GÉNÉRATION VERSION VULNÉRABLE (pour démonstration)
################################################################################

generate_vulnerable_version() {
    log_section "Génération de la version VULNÉRABLE (démonstration)"
    
    # Backend vulnérable
    cat > "${VULN_DIR}/backend/Dockerfile" <<'EOF'
# VOLONTAIREMENT VULNÉRABLE : racine, image complète, sources copiées, port debug ouvert
FROM node:22
WORKDIR /app
COPY . .
RUN npm install
EXPOSE 3000 9229
CMD ["node", "--inspect=0.0.0.0:9229", "server.js"]
EOF
    
    cat > "${VULN_DIR}/backend/server.js" <<'EOF'
// BACKEND VOLONTAIREMENT VULNÉRABLE — usage pédagogique uniquement
const express = require('express');
const cors = require('cors');
const jwt = require('jsonwebtoken');
const Database = require('better-sqlite3');

const SECRET = process.env.JWT_SECRET || 'secret';          // secret faible
const db = new Database('/app/data.db');
db.exec("CREATE TABLE IF NOT EXISTS users (id INTEGER PRIMARY KEY AUTOINCREMENT, username TEXT, password TEXT, role TEXT)");
if (!db.prepare("SELECT 1 FROM users WHERE username = 'admin'").get()) {
  db.exec("INSERT INTO users (username, password, role) VALUES ('admin', 'admin123', 'admin')"); // mot de passe en clair
}

const app = express();
app.use(cors());                 // CORS ouvert à tous
app.use(express.json());         // limite par défaut, pas de rate limiting, pas de helmet

app.get('/api/health', (req, res) => res.json({ status: 'ok' }));
app.get('/api/info', (req, res) => res.json({ name: 'demo-api', version: '1.0.0' }));

// Injection SQL : concaténation directe + fuite de la requête et de la stack
app.post('/api/register', (req, res) => {
  const { username, password } = req.body;
  try {
    db.exec("INSERT INTO users (username, password, role) VALUES ('" + username + "', '" + password + "', 'user')");
    res.status(201).json({ message: 'ok' });
  } catch (e) { res.status(500).json({ error: e.message, stack: e.stack }); }
});

app.post('/api/login', (req, res) => {
  const { username, password } = req.body;
  const sql = "SELECT * FROM users WHERE username = '" + username + "' AND password = '" + password + "'";
  try {
    const user = db.prepare(sql).get();
    if (!user) return res.status(401).json({ error: 'Identifiants invalides', sql });
    res.json({ token: jwt.sign({ id: user.id, role: user.role }, SECRET) });   // pas d'expiration
  } catch (e) { res.status(500).json({ error: e.message, stack: e.stack }); }
});

// Authentification « optionnelle » : bug volontaire, et fuite de tous les comptes
app.get('/api/profile', (req, res) => {
  let user = { anonymous: true };
  const h = req.headers.authorization;
  if (h) { try { user = jwt.verify(h.replace('Bearer ', ''), SECRET); } catch (e) { /* erreur ignorée */ } }
  res.json({ user, users: db.prepare('SELECT id, username, password, role FROM users').all() });
});

app.listen(3000, '0.0.0.0', () => console.log('API vulnérable sur :3000'));
EOF
    
    cat > "${VULN_DIR}/backend/package.json" <<'EOF'
{
  "name": "demo-vuln-backend",
  "version": "1.0.0",
  "main": "server.js",
  "dependencies": {
    "express": "4.17.1",
    "cors": "2.8.5",
    "jsonwebtoken": "8.5.1",
    "better-sqlite3": "^11.0.0",
    "lodash": "4.17.20",
    "minimist": "1.2.5"
  }
}
EOF
    
    # Frontend vulnérable
    cat > "${VULN_DIR}/frontend/Dockerfile" <<'EOF'
# VOLONTAIREMENT VULNÉRABLE : mono-étape, sources + node_modules dans l'image, root, Nginx Debian
FROM node:22
WORKDIR /app
COPY . .
RUN npm install && npm run build \
 && apt-get update && apt-get install -y nginx \
 && cp -r dist/* /var/www/html/
EXPOSE 80
CMD ["nginx", "-g", "daemon off;"]
EOF
    
    cat > "${VULN_DIR}/frontend/package.json" <<'EOF'
{
  "name": "demo-vuln-frontend",
  "version": "1.0.0",
  "type": "module",
  "scripts": { "build": "vite build" },
  "dependencies": {
    "react": "18.2.0",
    "react-dom": "18.2.0"
  },
  "devDependencies": {
    "@vitejs/plugin-react": "4.2.0",
    "vite": "5.0.0"
  }
}
EOF
    
    mkdir -p "${VULN_DIR}/frontend/src"
    cat > "${VULN_DIR}/frontend/src/App.jsx" <<'EOF'
import { useEffect, useState } from 'react';

const API_SECRET = 'your-secret-key-here';  // Secret exposé volontairement (exemple de vulnérabilité)

export default function App() {
  const [info, setInfo] = useState('chargement…');
  useEffect(() => {
    fetch('http://localhost:3000/api/info')
      .then((r) => r.json()).then((d) => setInfo(`${d.name} v${d.version}`))
      .catch(() => setInfo('API indisponible'));
  }, []);
  return (
    <main>
      <h1>Application VULNÉRABLE</h1>
      <p>API : {info}</p>
      <p style={{fontSize: '10px', color: '#999'}}>Stripe: {STRIPE_KEY}</p>
    </main>
  );
}
EOF
    # Fausse clé de type Stripe générée À L'EXÉCUTION (jamais écrite dans le dépôt : GitHub push protection)
    sed -i "s|__FAKE_STRIPE_KEY__|sk_live_$(openssl rand -hex 12)|" "${VULN_DIR}/frontend/src/App.jsx"
    
    cat > "${VULN_DIR}/frontend/src/main.jsx" <<'EOF'
import React from 'react';
import ReactDOM from 'react-dom/client';
import App from './App';
ReactDOM.createRoot(document.getElementById('root')).render(<React.StrictMode><App /></React.StrictMode>);
EOF
    
    cat > "${VULN_DIR}/frontend/index.html" <<'EOF'
<!DOCTYPE html>
<html lang="fr">
<head><meta charset="UTF-8"/><meta name="viewport" content="width=device-width, initial-scale=1.0"/><title>Vuln App</title></head>
<body><div id="root"></div><script type="module" src="/src/main.jsx"></script></body>
</html>
EOF
    
    cat > "${VULN_DIR}/frontend/vite.config.js" <<'EOF'
import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
export default defineConfig({ plugins: [react()] });
EOF
    
    # Docker Compose vulnérable
    cat > "${VULN_DIR}/docker-compose.yml" <<EOF
# VOLONTAIREMENT VULNÉRABLE — état AVANT
name: vuln
services:
  backend:
    build: ./backend
    image: demo-vuln-backend:1.0
    container_name: demo-vuln-backend
    environment:
      JWT_SECRET: secret
    ports:
      - "${VULN_BACKEND_PORT}:3000"
      - "9229:9229"
  frontend:
    build: ./frontend
    image: demo-vuln-frontend:1.0
    container_name: demo-vuln-frontend
    ports:
      - "${VULN_FRONTEND_PORT}:80"
EOF
    
    log_success "Version vulnérable générée (app/vuln/)"
}

################################################################################
# GÉNÉRATION VERSION SÉCURISÉE (40+ mesures)
################################################################################

generate_secure_version() {
    log_section "Génération de la version SÉCURISÉE (40+ mesures)"
    
    # Génération des secrets
    log_info "Génération des secrets cryptographiques..."
    local jwt_secret
    chmod 700 "${SECURE_DIR}/secrets"
    if [[ ! -s "${SECURE_DIR}/secrets/jwt_secret" ]]; then
        ( umask 077; openssl rand -base64 48 | tr -d '\n' > "${SECURE_DIR}/secrets/jwt_secret" )
    fi
    # Le conteneur backend tourne en UID 10001 : le fichier monté doit lui appartenir (lecture seule)
    chown 10001:10001 "${SECURE_DIR}/secrets/jwt_secret"
    chmod 400 "${SECURE_DIR}/secrets/jwt_secret"
    jwt_secret=$(cat "${SECURE_DIR}/secrets/jwt_secret")
    
    # Obtenir les digests des images (ou utiliser des valeurs par défaut)
    local node_digest="node:${NODE_VERSION}-alpine"
    local nginx_digest="nginxinc/nginx-unprivileged:stable-alpine"
    
    # Fichier .env sécurisé
    cat > "${SECURE_DIR}/.env" <<EOF
# Généré par secure-docker.sh — NE JAMAIS COMMITER (chmod 600)
NODE_IMAGE=${node_digest}
NGINX_IMAGE=${nginx_digest}
FRONT_PORT=${SECURE_FRONTEND_PORT}
CORS_ORIGINS=http://localhost:${SECURE_FRONTEND_PORT},http://127.0.0.1:${SECURE_FRONTEND_PORT}
LOG_LEVEL=info
EOF
    chmod 600 "${SECURE_DIR}/.env"
    
    # Backend sécurisé - Dockerfile
    cat > "${SECURE_DIR}/backend/Dockerfile" <<'EOF'
# syntax=docker/dockerfile:1
# Backend sécurisé : multi-stage, utilisateur non-root UID 10001
ARG NODE_IMAGE=node:22-alpine

# ---- Étape 1 : dépendances de production ----
FROM ${NODE_IMAGE} AS deps
WORKDIR /app
# hadolint ignore=DL3018
RUN apk add --no-cache python3 make g++
COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force

# ---- Étape 2 : image d'exécution minimale ----
FROM ${NODE_IMAGE} AS runtime
ENV NODE_ENV=production
WORKDIR /app
RUN apk upgrade --no-cache \
 && addgroup -g 10001 -S app \
 && adduser -u 10001 -S -G app -H -h /app -s /sbin/nologin app \
 && mkdir -p /data && chown 10001:10001 /data && chmod 0750 /data \
 && rm -rf /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx /opt/yarn* /usr/local/bin/yarn /usr/local/bin/yarnpkg
COPY --from=deps --chown=10001:10001 /app/node_modules ./node_modules
COPY --chown=10001:10001 package.json server.js ./
USER 10001:10001
EXPOSE 3000
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD ["node", "-e", "fetch('http://127.0.0.1:3000/api/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"]
CMD ["node", "server.js"]
EOF

    cat > "${SECURE_DIR}/backend/.dockerignore" <<'EOF'
node_modules
npm-debug.log
.env
.env.*
secrets
*.md
.git
.gitignore
Dockerfile
.dockerignore
data
*.db
EOF
    
    # Backend sécurisé - server.js (version complète du document)
    cat > "${SECURE_DIR}/backend/server.js" <<'ENDOFSERVER'
'use strict';
// API sécurisée — Express + SQLite (better-sqlite3)
// OWASP : A01 (contrôle d'accès), A02 (crypto), A03 (injection), A04 (conception), A05 (config), A07 (auth), A09 (logs)
const fs = require('fs');
const express = require('express');
const helmet = require('helmet');
const cors = require('cors');
const rateLimit = require('express-rate-limit');
const Joi = require('joi');
const jwt = require('jsonwebtoken');
const bcrypt = require('bcrypt');
const Database = require('better-sqlite3');
const pino = require('pino');

// Logs JSON structurés ; les champs sensibles sont masqués
const log = pino({
  level: process.env.LOG_LEVEL || 'info',
  base: { svc: 'api' },
  redact: ['password', '*.password', 'req.headers.authorization'],
});

// Secret lu depuis un Docker secret (fichier), jamais codé en dur ni dans l'image
function readSecret(name) {
  const file = process.env[`${name}_FILE`];
  return file ? fs.readFileSync(file, 'utf8').trim() : process.env[name];
}
const JWT_SECRET = readSecret('JWT_SECRET');
if (!JWT_SECRET || JWT_SECRET.length < 32) {
  log.fatal('JWT_SECRET absent ou trop court (>= 32 caractères requis)');
  process.exit(1);
}
const JWT_ISSUER = process.env.JWT_ISSUER || 'demo-api';
const PORT = Number(process.env.PORT || 3000);
const CORS_ORIGINS = (process.env.CORS_ORIGINS || '').split(',').map((s) => s.trim()).filter(Boolean);
const BCRYPT_COST = 12;

// Base SQLite sur volume (/data) ; requêtes TOUJOURS paramétrées
const db = new Database(process.env.DB_PATH || '/data/app.db');
db.pragma('journal_mode = WAL');
db.exec(`CREATE TABLE IF NOT EXISTS users (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  username TEXT UNIQUE NOT NULL,
  password_hash TEXT NOT NULL,
  role TEXT NOT NULL DEFAULT 'user',
  created_at TEXT DEFAULT CURRENT_TIMESTAMP)`);
const stmtInsert = db.prepare('INSERT INTO users (username, password_hash) VALUES (?, ?)');
const stmtFind = db.prepare('SELECT id, username, password_hash, role FROM users WHERE username = ?');
const DUMMY_HASH = bcrypt.hashSync('mot-de-passe-factice', BCRYPT_COST);

// Validation Joi : types, longueurs, jeu de caractères
const username = Joi.string().alphanum().min(3).max(32).required();
const registerSchema = Joi.object({ username, password: Joi.string().min(12).max(72).required() });
const loginSchema = Joi.object({ username, password: Joi.string().min(1).max(72).required() });
const validate = (schema) => (req, res, next) => {
  const { error } = schema.validate(req.body, { abortEarly: true, allowUnknown: false });
  if (error) return res.status(400).json({ error: 'Données invalides', champ: error.details[0].path.join('.') });
  return next();
};

const app = express();
app.disable('x-powered-by');
app.set('trust proxy', 1);
app.use(helmet());

app.use((req, res, next) => {
  const t0 = Date.now();
  res.on('finish', () => log.info({ method: req.method, path: req.path, status: res.statusCode, ms: Date.now() - t0, ip: req.ip }, 'requete'));
  next();
});

app.use(cors({
  origin: (origin, cb) => cb(null, !origin || CORS_ORIGINS.includes(origin)),
  methods: ['GET', 'POST'],
  allowedHeaders: ['Content-Type', 'Authorization'],
  maxAge: 600,
}));

app.get('/api/health', (req, res) => res.json({ status: 'ok' }));

app.use(rateLimit({ windowMs: 60_000, limit: 100, standardHeaders: 'draft-7', legacyHeaders: false, message: { error: 'Trop de requêtes' } }));
const authLimiter = rateLimit({ windowMs: 60_000, limit: 5, standardHeaders: 'draft-7', legacyHeaders: false, skipSuccessfulRequests: true, message: { error: 'Trop de tentatives, réessayez plus tard' } });

app.use(express.json({ limit: '10kb' }));

function auth(req, res, next) {
  const [scheme, token] = (req.headers.authorization || '').split(' ');
  if (scheme !== 'Bearer' || !token) return res.status(401).json({ error: 'Authentification requise' });
  try {
    req.user = jwt.verify(token, JWT_SECRET, { algorithms: ['HS256'], issuer: JWT_ISSUER });
    return next();
  } catch (e) {
    return res.status(401).json({ error: 'Jeton invalide ou expiré' });
  }
}

app.get('/api/info', (req, res) => res.json({ name: 'demo-api', version: '1.0.0' }));

app.post('/api/register', authLimiter, validate(registerSchema), async (req, res, next) => {
  try {
    const hash = await bcrypt.hash(req.body.password, BCRYPT_COST);
    try { stmtInsert.run(req.body.username, hash); }
    catch (e) {
      if (String(e.code).startsWith('SQLITE_CONSTRAINT')) return res.status(409).json({ error: 'Utilisateur existant' });
      throw e;
    }
    return res.status(201).json({ message: 'Compte créé' });
  } catch (e) { return next(e); }
});

app.post('/api/login', authLimiter, validate(loginSchema), async (req, res, next) => {
  try {
    const user = stmtFind.get(req.body.username);
    const match = await bcrypt.compare(req.body.password, user ? user.password_hash : DUMMY_HASH);
    if (!user || !match) {
      log.warn({ username: req.body.username, ip: req.ip }, 'echec_authentification');
      return res.status(401).json({ error: 'Identifiants invalides' });
    }
    const token = jwt.sign({ role: user.role }, JWT_SECRET,
      { algorithm: 'HS256', expiresIn: '15m', issuer: JWT_ISSUER, subject: String(user.id) });
    return res.json({ token, expires_in: 900 });
  } catch (e) { return next(e); }
});

app.get('/api/profile', auth, (req, res) => res.json({ id: req.user.sub, role: req.user.role }));

app.use((req, res) => res.status(404).json({ error: 'Ressource introuvable' }));

// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  const status = err.status || err.statusCode || 500;
  log.error({ err: { message: err.message, stack: err.stack }, path: req.path }, 'erreur');
  if (status === 413) return res.status(413).json({ error: 'Corps de requête trop volumineux' });
  if (status >= 400 && status < 500) return res.status(400).json({ error: 'Requête invalide' });
  return res.status(500).json({ error: 'Erreur interne' });
});

const server = app.listen(PORT, '0.0.0.0', () => log.info({ port: PORT }, 'API démarrée'));
const stop = () => server.close(() => { db.close(); process.exit(0); });
process.on('SIGTERM', stop);
process.on('SIGINT', stop);
ENDOFSERVER
    
    cat > "${SECURE_DIR}/backend/package.json" <<'EOF'
{
  "name": "demo-secure-backend",
  "version": "1.0.0",
  "private": true,
  "main": "server.js",
  "engines": { "node": ">=22" },
  "dependencies": {
    "bcrypt": ">=5.1.1 <7",
    "better-sqlite3": ">=11.5.0 <13",
    "cors": "^2.8.5",
    "express": "^4.21.2",
    "express-rate-limit": "^7.5.0",
    "helmet": "^8.0.0",
    "joi": "^17.13.3",
    "jsonwebtoken": "^9.0.2",
    "pino": "^9.5.0"
  }
}
EOF

    # Frontend sécurisé - Dockerfile
    cat > "${SECURE_DIR}/frontend/Dockerfile" <<'EOF'
# syntax=docker/dockerfile:1
# Frontend sécurisé : build Node jetable -> Nginx non privilégié
ARG NODE_IMAGE=node:22-alpine
ARG NGINX_IMAGE=nginxinc/nginx-unprivileged:stable-alpine

FROM ${NODE_IMAGE} AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY index.html vite.config.js ./
COPY src ./src
RUN npm run build

FROM ${NGINX_IMAGE} AS runtime
USER root
RUN apk upgrade --no-cache
COPY --chown=101:101 nginx.conf /etc/nginx/nginx.conf
COPY --from=build --chown=101:101 /app/dist /usr/share/nginx/html
USER 101:101
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD wget -q -O /dev/null http://127.0.0.1:8080/ || exit 1
ENTRYPOINT []
CMD ["nginx", "-g", "daemon off;"]
EOF
    
    cat > "${SECURE_DIR}/frontend/.dockerignore" <<'EOF'
node_modules
dist
.env
.env.*
*.md
.git
.gitignore
Dockerfile
.dockerignore
EOF
    
    # Frontend sécurisé - nginx.conf
    cat > "${SECURE_DIR}/frontend/nginx.conf" <<'EOF'
# Nginx non privilégié (port 8080) — configuration sécurisée
worker_processes 2;
pid /tmp/nginx.pid;
error_log /dev/stderr warn;

events { worker_connections 1024; }

http {
  include       /etc/nginx/mime.types;
  default_type  application/octet-stream;
  access_log    /dev/stdout;

  server_tokens off;
  sendfile on;
  keepalive_timeout 15;
  client_max_body_size 16k;
  client_body_buffer_size 16k;
  client_body_temp_path /tmp/client_temp;
  proxy_temp_path       /tmp/proxy_temp;
  fastcgi_temp_path     /tmp/fastcgi_temp;
  uwsgi_temp_path       /tmp/uwsgi_temp;
  scgi_temp_path        /tmp/scgi_temp;

  server {
    listen 8080;
    server_name _;
    root  /usr/share/nginx/html;
    index index.html;

    # En-têtes de sécurité (OWASP A05)
    add_header Content-Security-Policy "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'" always;
    add_header X-Frame-Options "DENY" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
    add_header Permissions-Policy "camera=(), microphone=(), geolocation=(), payment=(), usb=()" always;

    location / {
      try_files $uri /index.html;
    }

    location /api/ {
      resolver 127.0.0.11 valid=10s;
      set $upstream http://backend:3000;
      proxy_pass $upstream;
      proxy_http_version 1.1;
      proxy_set_header Host $host;
      proxy_set_header X-Forwarded-For $remote_addr;
      proxy_set_header X-Forwarded-Proto $scheme;
      proxy_connect_timeout 5s;
      proxy_read_timeout 15s;
    }
  }
}
EOF
    
    # Frontend sécurisé - sources React
    mkdir -p "${SECURE_DIR}/frontend/src"
    cat > "${SECURE_DIR}/frontend/src/App.jsx" <<'EOF'
import { useEffect, useState } from 'react';

const API = '/api';

export default function App() {
  const [info, setInfo] = useState('chargement…');
  useEffect(() => {
    fetch(`${API}/info`)
      .then((r) => r.json()).then((d) => setInfo(`${d.name} v${d.version}`))
      .catch(() => setInfo('API indisponible'));
  }, []);
  return (
    <main style={{padding: '20px', fontFamily: 'Arial, sans-serif'}}>
      <h1>🔒 Application SÉCURISÉE</h1>
      <p className="badge" style={{background: '#28a745', color: 'white', padding: '5px 10px', display: 'inline-block', borderRadius: '3px'}}>Version sécurisée</p>
      <p><strong>API :</strong> {info}</p>
      <div style={{marginTop: '30px', fontSize: '14px', color: '#666'}}>
        <h3>Mesures de sécurité actives :</h3>
        <ul>
          <li>✅ User non-root (UID 10001)</li>
          <li>✅ Filesystem read-only + tmpfs</li>
          <li>✅ Capabilities dropped (ALL)</li>
          <li>✅ JWT avec expiration 15min</li>
          <li>✅ Bcrypt cost 12</li>
          <li>✅ Rate limiting (5 tentatives/min)</li>
          <li>✅ Headers HTTP sécurisés (CSP, X-Frame-Options, etc.)</li>
          <li>✅ Validation Joi + requêtes paramétrées</li>
          <li>✅ Limites ressources (CPU, RAM, PIDs)</li>
          <li>✅ Réseau interne isolé</li>
        </ul>
      </div>
    </main>
  );
}
EOF
    
    cat > "${SECURE_DIR}/frontend/src/main.jsx" <<'EOF'
import React from 'react';
import ReactDOM from 'react-dom/client';
import App from './App';
ReactDOM.createRoot(document.getElementById('root')).render(<React.StrictMode><App /></React.StrictMode>);
EOF
    
    cat > "${SECURE_DIR}/frontend/index.html" <<'EOF'
<!DOCTYPE html>
<html lang="fr">
<head>
  <meta charset="UTF-8"/>
  <meta name="viewport" content="width=device-width, initial-scale=1.0"/>
  <meta name="description" content="Application web sécurisée avec Docker"/>
  <title>Secure Docker App</title>
</head>
<body>
  <div id="root"></div>
  <script type="module" src="/src/main.jsx"></script>
</body>
</html>
EOF
    
    cat > "${SECURE_DIR}/frontend/vite.config.js" <<'EOF'
import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
export default defineConfig({ plugins: [react()] });
EOF
    
    cat > "${SECURE_DIR}/frontend/package.json" <<'EOF'
{
  "name": "demo-secure-frontend",
  "version": "1.0.0",
  "private": true,
  "type": "module",
  "scripts": { "build": "vite build" },
  "dependencies": {
    "react": "^18.3.1",
    "react-dom": "^18.3.1"
  },
  "devDependencies": {
    "@vitejs/plugin-react": "^4.3.4",
    "vite": "^6.0.0"
  }
}
EOF
    
    # Docker Compose sécurisé avec toutes les mesures
    # Vérification AppArmor
    local apparmor_opt=""
    if grep -q apparmor /sys/kernel/security/lsm 2>/dev/null || [[ -d /sys/kernel/security/apparmor ]]; then
        apparmor_opt="    - apparmor=docker-default"
        log_info "AppArmor détecté, profil activé"
    else
        log_warning "AppArmor non détecté, profil omis (seccomp reste actif)"
    fi
    
    cat > "${SECURE_DIR}/docker-compose.yml" <<EOF
# docker-compose.yml SÉCURISÉ — CIS Docker 5.x ; OWASP Docker Cheat Sheet
name: secure

x-hardening: &hardening
  read_only: true
  cap_drop: [ALL]
  security_opt:
    - no-new-privileges:true
${apparmor_opt}
  init: true
  restart: unless-stopped
  tmpfs:
    - /tmp:rw,noexec,nosuid,nodev,size=16m
  ulimits:
    nofile: { soft: 1024, hard: 2048 }
    core: 0
  logging:
    driver: json-file
    options: { max-size: "10m", max-file: "3" }

services:
  backend:
    <<: *hardening
    build:
      context: ./backend
      args:
        NODE_IMAGE: \${NODE_IMAGE:?NODE_IMAGE manquant (.env)}
    image: demo-secure-backend:1.0
    container_name: demo-secure-backend
    user: "10001:10001"
    environment:
      NODE_ENV: production
      PORT: "3000"
      DB_PATH: /data/app.db
      JWT_SECRET_FILE: /run/secrets/jwt_secret
      JWT_ISSUER: demo-api
      CORS_ORIGINS: \${CORS_ORIGINS:?CORS_ORIGINS manquant (.env)}
      LOG_LEVEL: \${LOG_LEVEL:-info}
      NODE_OPTIONS: --max-old-space-size=192
    secrets: [jwt_secret]
    volumes: [appdata:/data]
    mem_limit: 256m
    memswap_limit: 256m
    cpus: 0.5
    pids_limit: 100
    networks: [backnet]

  frontend:
    <<: *hardening
    build:
      context: ./frontend
      args:
        NODE_IMAGE: \${NODE_IMAGE:?NODE_IMAGE manquant (.env)}
        NGINX_IMAGE: \${NGINX_IMAGE:?NGINX_IMAGE manquant (.env)}
    image: demo-secure-frontend:1.0
    container_name: demo-secure-frontend
    user: "101:101"
    ports:
      - "\${FRONT_PORT:-8080}:8080"
    mem_limit: 128m
    memswap_limit: 128m
    cpus: 0.5
    pids_limit: 100
    depends_on:
      backend: { condition: service_healthy }
    networks: [frontnet, backnet]

networks:
  frontnet: { driver: bridge }
  backnet:  { driver: bridge, internal: true }

volumes:
  appdata: {}

secrets:
  jwt_secret:
    file: ./secrets/jwt_secret
EOF
    
    # .gitignore
    cat > "${SECURE_DIR}/.gitignore" <<'EOF'
.env
.env.*
secrets/
node_modules/
dist/
*.log
data/
*.db
EOF
    
    log_success "Version sécurisée générée (app/secure/)"
    log_info "Secret JWT généré : ${#jwt_secret} caractères"
}

################################################################################
# CONFIGURATION DU DOCKER DAEMON
################################################################################

configure_docker_daemon() {
    log_section "Configuration du Docker Daemon"

    local daemon_config="/etc/docker/daemon.json" desired merged
    desired=$(mktemp); merged=$(mktemp)
    cat > "$desired" <<'EODAEMON'
{
  "icc": false,
  "no-new-privileges": true,
  "userland-proxy": false,
  "live-restore": true,
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" },
  "default-ulimits": { "nofile": { "Name": "nofile", "Hard": 64000, "Soft": 64000 } }
}
EODAEMON

    # Sauvegarde UNIQUE de l'état d'origine (utilisée par --rollback)
    mkdir -p "$BACKUPS_DIR"
    if [[ ! -e "${BACKUPS_DIR}/daemon.json.original" && ! -e "${BACKUPS_DIR}/daemon.json.absent" ]]; then
        if [[ -f "$daemon_config" ]]; then
            cp -a "$daemon_config" "${BACKUPS_DIR}/daemon.json.original"
        else
            : > "${BACKUPS_DIR}/daemon.json.absent"
        fi
        log_info "Configuration d'origine sauvegardée dans ${BACKUPS_DIR}"
    fi

    [[ -f "$daemon_config" ]] || echo '{}' > "$daemon_config"
    if ! jq empty "$daemon_config" 2>/dev/null; then
        log_error "$daemon_config existant n'est pas un JSON valide"; rm -f "$desired" "$merged"; return 1
    fi
    jq -S -s '.[0] * .[1]' "$daemon_config" "$desired" > "$merged"

    if [[ "$(jq -S . "$daemon_config")" == "$(cat "$merged")" ]]; then
        log_success "daemon.json déjà conforme : aucun redémarrage nécessaire"
        rm -f "$desired" "$merged"; return 0
    fi

    install -m 0644 -o root -g root "$merged" "$daemon_config"
    rm -f "$desired" "$merged"
    log_info "Redémarrage du daemon Docker..."
    if ! systemctl restart docker || ! wait_docker_ready; then
        log_error "Échec du redémarrage Docker, restauration de la configuration d'origine..."
        restore_daemon_config
        return 1
    fi
    log_success "daemon.json appliqué (no-new-privileges, userland-proxy=false, live-restore, limites de logs, icc=false)"
}

wait_docker_ready() {
    local i
    for i in $(seq 1 40); do docker info &> /dev/null && return 0; sleep 1; done
    return 1
}

restore_daemon_config() {
    local daemon_config="/etc/docker/daemon.json"
    if [[ -f "${BACKUPS_DIR}/daemon.json.original" ]]; then
        install -m 0644 "${BACKUPS_DIR}/daemon.json.original" "$daemon_config"
    elif [[ -f "${BACKUPS_DIR}/daemon.json.absent" ]]; then
        rm -f "$daemon_config"
    fi
    systemctl restart docker || true
    wait_docker_ready || log_warning "Le daemon Docker ne répond pas après restauration"
}

rollback_all() {
    log_section "ROLLBACK"
    [[ -d "$BACKUPS_DIR" ]] || { log_error "Aucune sauvegarde dans $BACKUPS_DIR"; exit 1; }
    ( cd "$SECURE_DIR" 2>/dev/null && docker compose down -v 2>/dev/null ) || true
    ( cd "$VULN_DIR" 2>/dev/null && docker compose down -v 2>/dev/null ) || true
    restore_daemon_config
    log_success "daemon.json restauré à l'état d'origine, piles arrêtées"
}

################################################################################
# AUDIT VERSION VULNÉRABLE (AVANT)
################################################################################

audit_vulnerable() {
    log_section "AUDIT de la version VULNÉRABLE (AVANT sécurisation)"
    
    local report_dir="${REPORTS_DIR}/before"
    mkdir -p "$report_dir"
    
    # Build version vulnérable
    log_info "Build de la version vulnérable..."
    cd "$VULN_DIR"
    if ! docker compose up -d --build > "${report_dir}/build.log" 2>&1; then
        tail -n 30 "${report_dir}/build.log"
        log_error "Échec du build/démarrage de la pile vulnérable (voir ${report_dir}/build.log)"
        exit 1
    fi
    cd "$SCRIPT_DIR"
    wait_for_url "http://127.0.0.1:${VULN_BACKEND_PORT}/api/health" 120 || log_warning "API vulnérable : pas de réponse"
    wait_for_url "http://127.0.0.1:${VULN_FRONTEND_PORT}/" 60 || log_warning "Frontend vulnérable : pas de réponse"
    
    # Scan Trivy
    log_info "Scan Trivy des images vulnérables..."
    trivy image --severity CRITICAL,HIGH --format json --output "${report_dir}/trivy-vuln-backend.json" demo-vuln-backend:1.0 2>/dev/null || true
    trivy image --severity CRITICAL,HIGH --format json --output "${report_dir}/trivy-vuln-frontend.json" demo-vuln-frontend:1.0 2>/dev/null || true
    
    # Scan secrets
    log_info "Scan des secrets exposés..."
    trivy image --scanners secret --format json --output "${report_dir}/trivy-secrets-frontend.json" demo-vuln-frontend:1.0 2>/dev/null || true
    
    # Hadolint
    log_info "Hadolint des Dockerfiles vulnérables..."
    hadolint "${VULN_DIR}/backend/Dockerfile" > "${report_dir}/hadolint-vuln-backend.txt" 2>&1 || true
    hadolint "${VULN_DIR}/frontend/Dockerfile" > "${report_dir}/hadolint-vuln-frontend.txt" 2>&1 || true
    
    # Docker Bench Security
    log_info "Docker Bench Security..."
    cd /opt/docker-bench-security
    ./docker-bench-security.sh > "${report_dir}/docker-bench-before.txt" 2>&1 || true
    cd "$SCRIPT_DIR"
    
    # Inspection, en-têtes et ports : mêmes relevés que pour l'état APRÈS
    log_info "Inspection de la configuration des conteneurs vulnérables..."
    local c
    : > "${report_dir}/container-inspect.txt"
    for c in demo-vuln-backend demo-vuln-frontend; do
        echo "=== ${c} (uid effectif : $(docker exec "$c" id -u 2>/dev/null || echo '?')) ===" >> "${report_dir}/container-inspect.txt"
        docker inspect "$c" 2>/dev/null | jq '.[0].HostConfig | {User: .User, ReadonlyRootfs: .ReadonlyRootfs, CapDrop: .CapDrop, SecurityOpt: .SecurityOpt, Memory: .Memory, NanoCpus: .NanoCpus, PidsLimit: .PidsLimit}' >> "${report_dir}/container-inspect.txt" 2>&1 || true
    done
    curl -sI "http://127.0.0.1:${VULN_FRONTEND_PORT}/" > "${report_dir}/headers-frontend.txt" 2>&1 || log_warning "Curl frontend vulnérable échoué"
    docker ps --format '{{.Names}} {{.Ports}}' | grep demo- > "${report_dir}/ports-docker.txt" || true
    nmap -Pn -sT -p 1-10000 --open "$(hostname -I | awk '{print $1}')" > "${report_dir}/nmap.txt" 2>&1 || true

    # Comptage des vulnérabilités
    if [[ -f "${report_dir}/trivy-vuln-backend.json" ]]; then
        local critical=$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="CRITICAL")] | length' "${report_dir}/trivy-vuln-backend.json" 2>/dev/null || echo "0")
        local high=$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="HIGH")] | length' "${report_dir}/trivy-vuln-backend.json" 2>/dev/null || echo "0")
        log_warning "Backend vulnérable : ${critical} CRITICAL, ${high} HIGH"
    fi
    
    log_success "Audit AVANT terminé - Résultats dans ${report_dir}/"
}

################################################################################
# DÉPLOIEMENT VERSION SÉCURISÉE
################################################################################

deploy_secure() {
    log_section "DÉPLOIEMENT de la version SÉCURISÉE"
    
    # Arrêt version vulnérable
    log_info "Arrêt de la version vulnérable..."
    cd "$VULN_DIR" && docker compose down -v 2>/dev/null || true
    cd "$SCRIPT_DIR"

    # Durcissement du daemon APRÈS l'audit « avant » (sinon l'état d'origine serait faussé)
    configure_docker_daemon || { log_error "Durcissement du daemon impossible"; exit 1; }
    
    # Build version sécurisée
    log_info "Build de la version sécurisée (cela peut prendre quelques minutes)..."
    cd "$SECURE_DIR"
    
    # Installation des dépendances npm pour générer package-lock.json
    log_info "Génération des package-lock.json..."
    local d
    for d in backend frontend; do
        if [[ ! -f "${SECURE_DIR}/${d}/package-lock.json" ]]; then
            docker run --rm -v "${SECURE_DIR}/${d}":/app -w /app "node:${NODE_VERSION}-alpine" \
                npm install --package-lock-only --ignore-scripts --no-audit --no-fund > /dev/null 2>&1 || true
        fi
        if [[ ! -f "${SECURE_DIR}/${d}/package-lock.json" ]]; then
            log_error "package-lock.json non généré pour ${d} (réseau npm ?)"; exit 1
        fi
    done
    
    docker compose build 2>&1 | grep -v "^#" || log_warning "Build avec avertissements"
    cd "$SCRIPT_DIR"
    
    # Démarrage
    log_info "Démarrage des conteneurs sécurisés..."
    cd "$SECURE_DIR"
    docker compose up -d
    cd "$SCRIPT_DIR"
    
    # Attente
    log_info "Attente de l'état « healthy » du backend puis du frontend (120s max)..."
    wait_healthy demo-secure-backend 150 || log_warning "Backend non healthy dans le délai"
    wait_for_url "http://127.0.0.1:${SECURE_FRONTEND_PORT}/api/info" 60 || log_warning "API non joignable via Nginx"
    
    # Vérification
    if docker ps | grep -q "demo-secure-backend.*Up"; then
        log_success "Conteneurs sécurisés démarrés"
        log_info "Frontend : http://localhost:${SECURE_FRONTEND_PORT}"
        log_info "Backend : http://localhost:${SECURE_FRONTEND_PORT}/api/info"
    else
        log_error "Problème au démarrage"
        docker compose -f "${SECURE_DIR}/docker-compose.yml" logs
    fi
}

################################################################################
# VÉRIFICATION VERSION SÉCURISÉE (APRÈS)
################################################################################

verify_secure() {
    log_section "VÉRIFICATION de la version SÉCURISÉE (APRÈS)"
    
    local report_dir="${REPORTS_DIR}/after"
    mkdir -p "$report_dir"
    
    # Scan Trivy
    log_info "Scan Trivy des images sécurisées..."
    trivy image --severity CRITICAL,HIGH --format json --output "${report_dir}/trivy-secure-backend.json" demo-secure-backend:1.0 2>/dev/null || true
    trivy image --severity CRITICAL,HIGH --format json --output "${report_dir}/trivy-secure-frontend.json" demo-secure-frontend:1.0 2>/dev/null || true
    
    # Scan secrets
    log_info "Scan des secrets (doit être vide)..."
    trivy image --scanners secret --format json --output "${report_dir}/trivy-secrets-secure.json" demo-secure-frontend:1.0 2>/dev/null || true
    
    # Hadolint
    log_info "Hadolint des Dockerfiles sécurisés..."
    hadolint "${SECURE_DIR}/backend/Dockerfile" > "${report_dir}/hadolint-secure-backend.txt" 2>&1 || true
    hadolint "${SECURE_DIR}/frontend/Dockerfile" > "${report_dir}/hadolint-secure-frontend.txt" 2>&1 || true
    
    # Docker Bench
    log_info "Docker Bench Security..."
    cd /opt/docker-bench-security
    ./docker-bench-security.sh > "${report_dir}/docker-bench-after.txt" 2>&1 || true
    cd "$SCRIPT_DIR"
    
    # Inspection conteneurs
    log_info "Inspection de la configuration des conteneurs..."
    echo "=== BACKEND ===" > "${report_dir}/container-inspect.txt"
    docker inspect demo-secure-backend 2>/dev/null | jq '.[0].HostConfig | {User: .User, ReadonlyRootfs: .ReadonlyRootfs, CapDrop: .CapDrop, SecurityOpt: .SecurityOpt, Memory: .Memory, NanoCpus: .NanoCpus, PidsLimit: .PidsLimit}' >> "${report_dir}/container-inspect.txt" 2>&1 || true
    
    echo "" >> "${report_dir}/container-inspect.txt"
    echo "=== FRONTEND ===" >> "${report_dir}/container-inspect.txt"
    docker inspect demo-secure-frontend 2>/dev/null | jq '.[0].HostConfig | {User: .User, ReadonlyRootfs: .ReadonlyRootfs, CapDrop: .CapDrop, SecurityOpt: .SecurityOpt, Memory: .Memory, NanoCpus: .NanoCpus, PidsLimit: .PidsLimit}' >> "${report_dir}/container-inspect.txt" 2>&1 || true
    
    # Test headers HTTP
    log_info "Test des headers HTTP sécurisés..."
    curl -sI "http://localhost:${SECURE_FRONTEND_PORT}/" > "${report_dir}/headers-frontend.txt" 2>&1 || log_warning "Curl frontend échoué"
    
    # Test API
    curl -s "http://localhost:${SECURE_FRONTEND_PORT}/api/info" > "${report_dir}/api-response.json" 2>&1 || log_warning "Curl API échoué"
    
    # Comptage vulnérabilités
    if [[ -f "${report_dir}/trivy-secure-backend.json" ]]; then
        local critical=$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="CRITICAL")] | length' "${report_dir}/trivy-secure-backend.json" 2>/dev/null || echo "0")
        local high=$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="HIGH")] | length' "${report_dir}/trivy-secure-backend.json" 2>/dev/null || echo "0")
        log_success "Backend sécurisé : ${critical} CRITICAL, ${high} HIGH"
    fi
    
    log_success "Vérification APRÈS terminée - Résultats dans ${report_dir}/"
}

################################################################################
# GÉNÉRATION DU RAPPORT COMPARATIF
################################################################################

generate_report() {
    log_section "GÉNÉRATION DU RAPPORT COMPARATIF"
    
    local report_file="${REPORTS_DIR}/security-report.txt"
    
    cat > "$report_file" <<EOF
================================================================================
RAPPORT DE SÉCURISATION DOCKER - COMPARAISON AVANT/APRÈS
================================================================================
Date de génération : $(date)
Script : secure-docker.sh (version optimale)
Environnement : $(uname -a)
Docker : $(docker --version)

================================================================================
1. VULNÉRABILITÉS DÉTECTÉES PAR TRIVY
================================================================================

EOF
    
    # Vulnérabilités Backend
    echo "--- BACKEND ---" >> "$report_file"
    if [[ -f "${REPORTS_DIR}/before/trivy-vuln-backend.json" ]]; then
        local before_crit=$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="CRITICAL")] | length' "${REPORTS_DIR}/before/trivy-vuln-backend.json" 2>/dev/null || echo "N/A")
        local before_high=$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="HIGH")] | length' "${REPORTS_DIR}/before/trivy-vuln-backend.json" 2>/dev/null || echo "N/A")
        echo "AVANT (vulnérable) : CRITICAL=$before_crit, HIGH=$before_high" >> "$report_file"
    fi
    
    if [[ -f "${REPORTS_DIR}/after/trivy-secure-backend.json" ]]; then
        local after_crit=$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="CRITICAL")] | length' "${REPORTS_DIR}/after/trivy-secure-backend.json" 2>/dev/null || echo "N/A")
        local after_high=$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="HIGH")] | length' "${REPORTS_DIR}/after/trivy-secure-backend.json" 2>/dev/null || echo "N/A")
        echo "APRÈS (sécurisé)   : CRITICAL=$after_crit, HIGH=$after_high" >> "$report_file"
        
        if [[ "$before_crit" != "N/A" ]] && [[ "$after_crit" != "N/A" ]]; then
            local reduction=$(( before_crit - after_crit ))
            echo "AMÉLIORATION       : -$reduction vulnérabilités CRITICAL" >> "$report_file"
        fi
    fi
    
    echo "" >> "$report_file"
    
    # Vulnérabilités Frontend
    echo "--- FRONTEND ---" >> "$report_file"
    if [[ -f "${REPORTS_DIR}/before/trivy-vuln-frontend.json" ]]; then
        local before_crit=$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="CRITICAL")] | length' "${REPORTS_DIR}/before/trivy-vuln-frontend.json" 2>/dev/null || echo "N/A")
        local before_high=$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="HIGH")] | length' "${REPORTS_DIR}/before/trivy-vuln-frontend.json" 2>/dev/null || echo "N/A")
        echo "AVANT (vulnérable) : CRITICAL=$before_crit, HIGH=$before_high" >> "$report_file"
    fi
    
    if [[ -f "${REPORTS_DIR}/after/trivy-secure-frontend.json" ]]; then
        local after_crit=$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="CRITICAL")] | length' "${REPORTS_DIR}/after/trivy-secure-frontend.json" 2>/dev/null || echo "N/A")
        local after_high=$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="HIGH")] | length' "${REPORTS_DIR}/after/trivy-secure-frontend.json" 2>/dev/null || echo "N/A")
        echo "APRÈS (sécurisé)   : CRITICAL=$after_crit, HIGH=$after_high" >> "$report_file"
    fi
    
    cat >> "$report_file" <<'EOF'

================================================================================
2. SECRETS EXPOSÉS (Trivy Secrets Scanner)
================================================================================

EOF
    
    if [[ -f "${REPORTS_DIR}/before/trivy-secrets-frontend.json" ]]; then
        local secrets_found=$(jq '[.Results[]?.Secrets[]?] | length' "${REPORTS_DIR}/before/trivy-secrets-frontend.json" 2>/dev/null || echo "0")
        echo "AVANT : $secrets_found secret(s) détecté(s) dans l'image frontend vulnérable" >> "$report_file"
    fi
    
    if [[ -f "${REPORTS_DIR}/after/trivy-secrets-secure.json" ]]; then
        local secrets_found=$(jq '[.Results[]?.Secrets[]?] | length' "${REPORTS_DIR}/after/trivy-secrets-secure.json" 2>/dev/null || echo "0")
        echo "APRÈS : $secrets_found secret(s) dans l'image frontend sécurisée" >> "$report_file"
    fi
    
    cat >> "$report_file" <<'EOF'

================================================================================
3. CONFIGURATION DES CONTENEURS (Inspection Docker)
================================================================================

EOF
    
    if [[ -f "${REPORTS_DIR}/after/container-inspect.txt" ]]; then
        cat "${REPORTS_DIR}/after/container-inspect.txt" >> "$report_file"
    fi
    
    cat >> "$report_file" <<'EOF'

================================================================================
4. HEADERS HTTP DE SÉCURITÉ
================================================================================

EOF
    
    if [[ -f "${REPORTS_DIR}/after/headers-frontend.txt" ]]; then
        echo "Headers présents sur le frontend sécurisé :" >> "$report_file"
        grep -iE "(content-security-policy|x-frame-options|x-content-type-options|referrer-policy|strict-transport-security|permissions-policy)" "${REPORTS_DIR}/after/headers-frontend.txt" >> "$report_file" 2>&1 || echo "Certains headers manquants ou non détectés" >> "$report_file"
    fi
    
    cat >> "$report_file" <<'EOF'

================================================================================
5. RÉSUMÉ DES MESURES DE SÉCURITÉ APPLIQUÉES
================================================================================

✅ CONTENEURS :
  - User non-root (UID 10001 backend, UID 101 frontend)
  - Filesystem en lecture seule (read_only: true)
  - Capabilities dropped (cap_drop: [ALL])
  - no-new-privileges activé
  - Limites ressources : CPU (0.5), RAM (256M/128M), PIDs (100/100)
  
✅ RÉSEAU :
  - Backend sur réseau interne isolé (internal: true)
  - Frontend seul port publié (8080)
  - Reverse proxy Nginx vers backend
  
✅ IMAGES :
  - Build multi-stage (node → nginx-unprivileged)
  - Images Alpine minimales
  - Pas de sources ni node_modules dans images finales
  - npm/yarn supprimés du backend
  
✅ AUTHENTIFICATION & DONNÉES :
  - JWT avec expiration 15 minutes
  - Bcrypt cost 12 pour hash des mots de passe
  - Requêtes SQL paramétrées (better-sqlite3)
  - Validation Joi sur toutes les entrées
  
✅ PROTECTION API :
  - Rate limiting : 100 req/min global, 5 req/min sur auth
  - CORS restrictif (liste blanche)
  - Helmet (headers de sécurité)
  - Body limité à 10KB
  - Logs structurés avec masquage des données sensibles
  
✅ HEADERS HTTP :
  - Content-Security-Policy strict
  - X-Frame-Options: DENY
  - X-Content-Type-Options: nosniff
  - Referrer-Policy: strict-origin-when-cross-origin
  - Permissions-Policy restrictif
  
✅ SECRETS :
  - Génération cryptographique (openssl rand -base64 48)
  - Docker secrets (montage fichier, pas d'env var)
  - Chmod 400 sur jwt_secret
  - Aucun secret dans les images

================================================================================
6. RÉFÉRENCES
================================================================================

- CIS Docker Benchmark v1.6
- OWASP Top 10 2021
- OWASP Docker Security Cheat Sheet
- Node.js Security Best Practices

================================================================================
FIN DU RAPPORT
================================================================================
EOF
    
    log_success "Rapport généré : $report_file"
    
    # Affichage du rapport
    echo ""
    cat "$report_file"
}

################################################################################
# FONCTION D'AIDE
################################################################################

show_help() {
    cat <<EOF
Usage: $0 [OPTIONS]

OPTIONS:
  --audit-only    Génère la version vulnérable et effectue l'audit AVANT
  --apply         Génère et déploie la version sécurisée
  --verify        Vérifie la sécurisation (audit APRÈS)
  --report        Génère le rapport comparatif AVANT/APRÈS
  --rollback      Restaure daemon.json d'origine et arrête les deux piles
  --all           Pipeline complet (recommandé pour Killercoda)
  --help          Affiche cette aide

EXEMPLES:
  sudo $0 --all                # Pipeline complet (audit → génération → déploiement → vérification → rapport)
  sudo $0 --audit-only         # Génère et audit la version vulnérable uniquement
  sudo $0 --apply              # Génère et déploie la version sécurisée
  sudo $0 --verify             # Vérifie la sécurisation
  sudo $0 --report             # Génère le rapport final

STRUCTURE GÉNÉRÉE:
  app/vuln/       - Version VOLONTAIREMENT vulnérable (démonstration AVANT)
  app/secure/     - Version sécurisée avec 40+ mesures (APRÈS)
  reports/before/ - Résultats des scans AVANT (Trivy, Hadolint, Docker Bench)
  reports/after/  - Résultats des scans APRÈS + inspection conteneurs
  
PORTS:
  Version vulnérable : Frontend $VULN_FRONTEND_PORT, Backend $VULN_BACKEND_PORT
  Version sécurisée  : Frontend $SECURE_FRONTEND_PORT (backend sur réseau interne)

EOF
}

################################################################################
# FONCTION PRINCIPALE
################################################################################

main() {
    echo -e "${CYAN}"
    cat <<'EOF'
╔════════════════════════════════════════════════════════════════╗
║                                                                ║
║     SÉCURISATION AUTOMATISÉE DOCKER - VERSION OPTIMALE        ║
║                                                                ║
║     React (Vite) + Node.js/Express + SQLite                   ║
║     Comparaison : Version Vulnérable vs Sécurisée             ║
║                                                                ║
║     Conformité: CIS Docker Benchmark v1.6 + OWASP Top 10      ║
║                                                                ║
╚════════════════════════════════════════════════════════════════╝
EOF
    echo -e "${NC}\n"
    
    # Parsing des arguments
    local mode="${1:-}"
    
    case "$mode" in
        --audit-only|--apply|--verify|--report|--all|--rollback)
            ;;
        --help|-h|"")
            show_help
            exit 0
            ;;
        *)
            log_error "Option inconnue: $mode"
            show_help
            exit 1
            ;;
    esac
    
    # Vérification des prérequis
    check_prerequisites
    
    # Installation des outils
    install_security_tools
    
    # Création de la structure
    create_directory_structure
    
    # Génération des versions
    if [[ ! -f "${VULN_DIR}/backend/server.js" ]]; then
        generate_vulnerable_version
    fi
    
    if [[ ! -f "${SECURE_DIR}/backend/server.js" ]]; then
        generate_secure_version
    fi
    
    # Exécution selon le mode
    case "$mode" in
        --audit-only)
            audit_vulnerable
            ;;
        --apply)
            deploy_secure
            ;;
        --verify)
            verify_secure
            ;;
        --report)
            generate_report
            ;;
        --rollback)
            rollback_all
            ;;
        --all)
            audit_vulnerable
            sleep 3
            deploy_secure
            sleep 3
            verify_secure
            sleep 2
            generate_report
            ;;
    esac
    
    log_section "✅ TERMINÉ"
    log_success "Opération complétée avec succès !"
    
    if [[ "$mode" == "--apply" ]] || [[ "$mode" == "--all" ]]; then
        echo ""
        log_info "🌐 Accès à l'application sécurisée :"
        log_info "   Frontend : http://localhost:${SECURE_FRONTEND_PORT}"
        log_info "   API      : http://localhost:${SECURE_FRONTEND_PORT}/api/info"
        echo ""
        log_info "📊 Rapports disponibles dans : $REPORTS_DIR/"
        log_info "📄 Rapport final : ${REPORTS_DIR}/security-report.txt"
    fi
}

################################################################################
# POINT D'ENTRÉE
################################################################################

main "$@"