# 🚀 Guide de Démarrage Rapide - Killercoda

## ⚡ Installation en 3 Commandes

```bash
# 1. Cloner ou créer le projet
mkdir -p ~/secure-docker-project && cd ~/secure-docker-project

# 2. Rendre le script exécutable
chmod +x secure-docker.sh

# 3. Lancer le pipeline complet
sudo ./secure-docker.sh --all
```

**Durée estimée :** 8-12 minutes

---

## 📺 Sortie Attendue

```
╔════════════════════════════════════════════════════════════════╗
║     SÉCURISATION AUTOMATISÉE DOCKER - VERSION OPTIMALE        ║
║     React (Vite) + Node.js/Express + SQLite                   ║
║     Comparaison : Version Vulnérable vs Sécurisée             ║
║     Conformité: CIS Docker Benchmark v1.6 + OWASP Top 10      ║
╚════════════════════════════════════════════════════════════════╝

[INFO] Vérification des prérequis
[OK] Exécution en tant que root
[OK] Docker installé : 24.0.7
[OK] Docker daemon actif
[OK] Docker Compose installé
[OK] Connexion réseau OK
[OK] Espace disque suffisant (25GB disponible)

[INFO] Installation des outils de sécurité
[INFO] Installation de Trivy (scanner de vulnérabilités)...
[OK] Trivy installé
[INFO] Installation de Hadolint (linter Dockerfile)...
[OK] Hadolint installé
[INFO] Installation de Docker Bench Security...
[OK] Docker Bench Security installé
[OK] Node.js déjà installé (v18.19.0)
[OK] Tous les outils de sécurité sont prêts

[INFO] Création de la structure de répertoires
[OK] Structure de répertoires créée

[INFO] Génération de la version VULNÉRABLE (démonstration)
[OK] Version vulnérable générée (app/vuln/)

[INFO] Génération de la version SÉCURISÉE (40+ mesures)
[INFO] Génération des secrets cryptographiques...
[OK] Version sécurisée générée (app/secure/)
[INFO] Secret JWT généré : 64 caractères

[INFO] Configuration du Docker Daemon
[INFO] Configuration existante sauvegardée
[OK] Configuration daemon.json créée
[INFO] Redémarrage du daemon Docker...
[OK] Docker daemon redémarré avec succès

[INFO] AUDIT de la version VULNÉRABLE (AVANT sécurisation)
[INFO] Build de la version vulnérable...
[INFO] Scan Trivy des images vulnérables...
[INFO] Scan des secrets exposés...
[INFO] Hadolint des Dockerfiles vulnérables...
[INFO] Docker Bench Security...
[WARN] Backend vulnérable : 23 CRITICAL, 58 HIGH
[OK] Audit AVANT terminé - Résultats dans reports/before/

[INFO] DÉPLOIEMENT de la version SÉCURISÉE
[INFO] Arrêt de la version vulnérable...
[INFO] Build de la version sécurisée (cela peut prendre quelques minutes)...
[INFO] Génération des package-lock.json...
[INFO] Démarrage des conteneurs sécurisés...
[INFO] Attente du démarrage complet (45s)...
[OK] Conteneurs sécurisés démarrés
[INFO] Frontend : http://localhost:8080
[INFO] Backend : http://localhost:8080/api/info

[INFO] VÉRIFICATION de la version SÉCURISÉE (APRÈS)
[INFO] Scan Trivy des images sécurisées...
[INFO] Scan des secrets (doit être vide)...
[INFO] Hadolint des Dockerfiles sécurisés...
[INFO] Docker Bench Security...
[INFO] Inspection de la configuration des conteneurs...
[INFO] Test des headers HTTP sécurisés...
[INFO] Test API...
[OK] Backend sécurisé : 0 CRITICAL, 2 HIGH
[OK] Vérification APRÈS terminée - Résultats dans reports/after/

[INFO] GÉNÉRATION DU RAPPORT COMPARATIF
[OK] Rapport généré : reports/security-report.txt

================================================================================
RAPPORT DE SÉCURISATION DOCKER - COMPARAISON AVANT/APRÈS
================================================================================
[... contenu du rapport ...]

[OK] ✅ TERMINÉ
[OK] Opération complétée avec succès !

[INFO] 🌐 Accès à l'application sécurisée :
[INFO]    Frontend : http://localhost:8080
[INFO]    API      : http://localhost:8080/api/info

[INFO] 📊 Rapports disponibles dans : reports/
[INFO] 📄 Rapport final : reports/security-report.txt
```

---

## 🌐 Accès aux Applications

### Version Vulnérable (arrêtée après audit)
- Frontend : `http://localhost:8000`
- Backend : `http://localhost:3000`
- Debug : `http://localhost:9229`

### Version Sécurisée (active)
- **Frontend** : `http://localhost:8080`
- **API** (via reverse proxy) : `http://localhost:8080/api/info`
- Backend non exposé directement (réseau interne)

---

## ✅ Vérifications Post-Exécution

### 1. Conteneurs actifs

```bash
docker ps
```

**Attendu :**
```
CONTAINER ID   IMAGE                       STATUS                  PORTS
abc123...      demo-secure-frontend:1.0    Up 2 minutes (healthy)  0.0.0.0:8080->8080/tcp
def456...      demo-secure-backend:1.0     Up 2 minutes (healthy)  3000/tcp
```

### 2. Test Frontend

```bash
curl -s http://localhost:8080/ | head -20
```

**Attendu :** HTML avec `<h1>🔒 Application SÉCURISÉE</h1>`

### 3. Test API

```bash
curl -s http://localhost:8080/api/info | jq .
```

**Attendu :**
```json
{
  "name": "demo-api",
  "version": "1.0.0"
}
```

### 4. Headers de Sécurité

```bash
curl -sI http://localhost:8080/ | grep -iE "x-frame|csp|nosniff|referrer|permissions"
```

**Attendu (6 headers) :**
```
content-security-policy: default-src 'self'; script-src 'self'; ...
x-frame-options: DENY
x-content-type-options: nosniff
referrer-policy: strict-origin-when-cross-origin
strict-transport-security: max-age=31536000; includeSubDomains
permissions-policy: camera=(), microphone=(), geolocation=(), payment=(), usb=()
```

### 5. User Non-Root

```bash
docker exec demo-secure-backend id
```

**Attendu :**
```
uid=10001(app) gid=10001(app) groups=10001(app)
```

### 6. Filesystem Read-Only

```bash
docker exec demo-secure-backend touch /test.txt
```

**Attendu :**
```
touch: cannot touch '/test.txt': Read-only file system
```

### 7. Capabilities

```bash
docker inspect demo-secure-backend | jq '.[0].HostConfig.CapDrop'
```

**Attendu :**
```json
["ALL"]
```

### 8. Scan Trivy

```bash
trivy image --severity CRITICAL demo-secure-backend:1.0
```

**Attendu :**
```
Total: 0 (CRITICAL: 0)
```

---

## 📊 Consulter les Rapports

### Rapport Principal

```bash
cat reports/security-report.txt
```

### Vulnérabilités Trivy (AVANT)

```bash
jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="CRITICAL")] | length' \
   reports/before/trivy-vuln-backend.json
```

### Vulnérabilités Trivy (APRÈS)

```bash
jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="CRITICAL")] | length' \
   reports/after/trivy-secure-backend.json
```

### Configuration Conteneurs

```bash
cat reports/after/container-inspect.txt
```

### Docker Bench Score

```bash
# Compter les PASS/WARN/FAIL
grep -c "^\[PASS\]" reports/after/docker-bench-after.txt
grep -c "^\[WARN\]" reports/after/docker-bench-after.txt
grep -c "^\[FAIL\]" reports/after/docker-bench-after.txt
```

---

## 🧪 Tests d'Attaque (Optionnels)

### Test 1 : SQL Injection (doit échouer)

```bash
curl -X POST http://localhost:8080/api/login \
  -H "Content-Type: application/json" \
  -d '{"username":"admin'"'"' OR 1=1 --","password":"x"}'
```

**Attendu :**
```json
{"error":"Données invalides","champ":"username"}
```

### Test 2 : Rate Limiting

```bash
for i in {1..10}; do
  curl -s -X POST http://localhost:8080/api/login \
    -H "Content-Type: application/json" \
    -d '{"username":"test","password":"test123456789"}'
  echo " (tentative $i)"
done
```

**Attendu :** À partir de la 6ème tentative :
```json
{"error":"Trop de tentatives, réessayez plus tard"}
```

### Test 3 : JWT sans token (doit échouer)

```bash
curl -s http://localhost:8080/api/profile
```

**Attendu :**
```json
{"error":"Authentification requise"}
```

### Test 4 : CORS non autorisé

```bash
curl -sI http://localhost:8080/api/info \
  -H "Origin: http://evil.com" | grep -i access-control
```

**Attendu :** Aucun header `Access-Control-Allow-Origin`

### Test 5 : Fork Bomb (doit être bloqué)

```bash
docker exec demo-secure-backend sh -c ':(){ :|:& };:' 2>&1
```

**Attendu :**
```
sh: can't fork: Resource temporarily unavailable
```

(PIDs limités à 100)

---

## 📁 Structure Finale

```bash
tree -L 3 -a
```

```
.
├── app/
│   ├── vuln/              # Version vulnérable (21 défauts)
│   │   ├── backend/
│   │   ├── frontend/
│   │   └── docker-compose.yml
│   └── secure/            # Version sécurisée (43 mesures)
│       ├── backend/
│       ├── frontend/
│       ├── secrets/jwt_secret
│       ├── .env
│       └── docker-compose.yml
├── reports/
│   ├── before/            # Audit version vulnérable
│   ├── after/             # Audit version sécurisée
│   └── security-report.txt
├── backups/
│   └── original/daemon.json.backup.*
├── secure-docker.sh       # Script principal
├── README.md
├── ETAPE3-RESUME.md
└── GUIDE-KILLERCODA.md   # Ce fichier
```

---

## 🔧 Commandes Utiles

### Logs en temps réel

```bash
# Backend
docker logs -f demo-secure-backend

# Frontend
docker logs -f demo-secure-frontend

# Tous
docker compose -f app/secure/docker-compose.yml logs -f
```

### Statistiques ressources

```bash
docker stats --no-stream
```

### Inspection réseau

```bash
docker network inspect secure_backnet
docker network inspect secure_frontnet
```

### Arrêt et nettoyage

```bash
# Arrêt version sécurisée
cd app/secure && docker compose down -v

# Nettoyage complet
docker system prune -af --volumes
```

### Redémarrage

```bash
cd app/secure && docker compose up -d
```

---

## 🆘 Dépannage

### Problème : "Docker daemon non actif"

```bash
sudo systemctl start docker
sudo systemctl status docker
```

### Problème : "Port déjà utilisé"

```bash
# Identifier le processus
sudo lsof -i :8080
sudo lsof -i :3000

# Arrêter les conteneurs existants
docker ps -a
docker stop $(docker ps -aq)
```

### Problème : "Espace disque insuffisant"

```bash
# Nettoyer les images et conteneurs non utilisés
docker system prune -af

# Vérifier l'espace
df -h
```

### Problème : "Build échoue"

```bash
# Vérifier les logs complets
cd app/secure
docker compose build --progress=plain

# Réessayer avec cache désactivé
docker compose build --no-cache
```

### Problème : "Trivy timeout"

```bash
# Augmenter le timeout
export TRIVY_TIMEOUT=10m
trivy image demo-secure-backend:1.0
```

---

## ✅ Checklist de Validation

- [ ] Script exécuté sans erreur
- [ ] 2 conteneurs actifs (frontend + backend)
- [ ] Frontend accessible sur http://localhost:8080
- [ ] API répond sur /api/info
- [ ] 6 headers de sécurité présents
- [ ] User non-root (UID 10001)
- [ ] Filesystem read-only vérifié
- [ ] Capabilities = ALL dropped
- [ ] Rate limiting fonctionne (10 tentatives)
- [ ] Trivy : 0 CRITICAL
- [ ] Rapport security-report.txt généré
- [ ] Docker Bench score > 85%

---

## 📚 Références

- **CIS Docker Benchmark** : https://www.cisecurity.org/benchmark/docker
- **OWASP Top 10 2021** : https://owasp.org/www-project-top-ten/
- **Docker Security** : https://docs.docker.com/develop/security-best-practices/
- **Trivy** : https://aquasecurity.github.io/trivy/
- **Hadolint** : https://github.com/hadolint/hadolint

---

**🎉 Projet prêt pour validation académique !**

Pour l'étape 4 (tests détaillés) et l'étape 5 (rapport technique), demandez la suite.
