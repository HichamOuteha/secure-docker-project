# 🔒 Sécurisation Automatisée d'un Conteneur Docker

**Projet DevSecOps** : Automatisation de la sécurisation d'une application web (React + Node.js/Express) dans Docker

**Conformité** : CIS Docker Benchmark, OWASP Top 10, Docker Security Best Practices

**Environnement cible** : Killercoda (Ubuntu, Docker préinstallé, root)

---

## 📋 Table des Matières

1. [Description](#description)
2. [Architecture](#architecture)
3. [Mesures de Sécurité](#mesures-de-sécurité)
4. [Installation](#installation)
5. [Utilisation](#utilisation)
6. [Tests et Validation](#tests-et-validation)
7. [Résultats Attendus](#résultats-attendus)
8. [Références](#références)

---

## 📖 Description

Ce projet implémente un script Bash (`secure-docker.sh`) qui :

- ✅ Génère automatiquement une application web complète (frontend React + backend API Node.js)
- ✅ Applique 30+ mesures de sécurité Docker conformes aux standards CIS et OWASP
- ✅ Effectue des audits automatisés (Trivy, Hadolint, Docker Bench Security)
- ✅ Produit des rapports comparatifs AVANT/APRÈS avec métriques détaillées

---

## 🏗️ Architecture

```
┌─────────────────┐         ┌─────────────────┐
│   Frontend      │         │    Backend      │
│   (React)       │◄───────►│  (Node/Express) │
│   Nginx         │  HTTP   │   + JWT Auth    │
│   Port 3000     │         │   Port 5000     │
└────────┬────────┘         └────────┬────────┘
         │                           │
         └───────────┬───────────────┘
                     │
              Docker Bridge
             (secure-network)
```

### Technologies

- **Frontend** : React 18 + Nginx (nginx-unprivileged)
- **Backend** : Node.js 18 + Express + JWT + Helmet + Rate Limiting
- **Base images** : Alpine Linux (images minimales)
- **Orchestration** : Docker Compose 3.8

---

## 🔐 Mesures de Sécurité

### Frontend (React + Nginx)

| Mesure | Implémentation | Référence |
|--------|----------------|-----------|
| Build multi-stage | 2 stages : build (node:alpine) → production (nginx-unprivileged) | CIS 4.9 |
| Headers HTTP | CSP, X-Frame-Options, X-Content-Type-Options, HSTS, Referrer-Policy | OWASP A05 |
| Masquage version | `server_tokens off` dans nginx.conf | CIS 5.4 |
| Scan dépendances | `npm audit` + package-lock.json | OWASP A06 |
| Détection secrets | Vérification REACT_APP_* avec mots-clés sensibles | OWASP A07 |

### Backend (Node.js/Express)

| Mesure | Implémentation | Référence |
|--------|----------------|-----------|
| Authentification | JWT avec secret 256 bits, expiration 15min | OWASP A07 |
| Hash mots de passe | bcrypt (10 rounds) | OWASP A02 |
| Middlewares sécurité | Helmet, CORS restrictif, express-rate-limit | OWASP Top 10 |
| Validation entrées | Joi schemas, requêtes paramétrées | OWASP A03 |
| Rate limiting | 5 req/15min sur /login, 100 req/15min global | OWASP A04 |
| Limitation payload | 10kb max sur express.json() | OWASP A04 |
| Gestion erreurs | Pas de stack trace en production | OWASP A05 |

### Docker - Conteneurs

| Mesure | Implémentation | Référence |
|--------|----------------|-----------|
| Utilisateur non-root | UID 1000 (backend), UID 101 (frontend) | CIS 4.1 |
| Filesystem read-only | `read_only: true` + tmpfs sur /tmp | CIS 5.12 |
| Capabilities | `cap_drop: ALL` | CIS 5.3 |
| No new privileges | `security_opt: no-new-privileges:true` | CIS 5.25 |
| Limite mémoire | 512M backend, 256M frontend | CIS 5.10 |
| Limite CPU | 1.0 cpu backend, 0.5 cpu frontend | CIS 5.11 |
| Limite processus | pids_limit: 100 (backend), 50 (frontend) | CIS 5.28 |
| Réseau isolé | Bridge dédié `secure-network` | CIS 5.1 |
| Healthcheck | Vérification /health toutes les 30s | CIS 4.6 |

### Docker - Images

| Mesure | Implémentation | Référence |
|--------|----------------|-----------|
| Images minimales | Alpine Linux (20MB vs 124MB Debian) | CIS 4.3 |
| Scan vulnérabilités | Trivy (seuil 0 CRITICAL) | OWASP Container |
| Lint Dockerfile | Hadolint (DL3008, DL3009, DL4006...) | Hadolint Rules |
| .dockerignore | Exclusion node_modules, .git, .env, secrets | CIS 4.9 |
| Tags fixes | Pas de `latest`, versions fixes | CIS 4.9 |
| Prod-only deps | `npm ci --only=production` | OWASP A06 |

### Secrets

| Mesure | Implémentation | Référence |
|--------|----------------|-----------|
| Génération sécurisée | `openssl rand -hex 32` (256 bits) | NIST SP 800-132 |
| Protection fichier | .env en chmod 600, .gitignore | OWASP A07 |
| Scan secrets | Trivy mode secrets sur images | OWASP A07 |
| Pas de hardcoding | Variables d'environnement uniquement | CIS 4.10 |

### Système Hôte

| Mesure | Implémentation | Référence |
|--------|----------------|-----------|
| Docker daemon | /etc/docker/daemon.json sécurisé | CIS 2.1-2.18 |
| Logs limités | max-size: 10m, max-file: 3 | CIS 2.12 |
| Pare-feu | UFW : deny all + allow ports minimaux | CIS Linux |
| Audit système | Docker Bench Security (100+ checks) | CIS Docker |

---

## 🚀 Installation

### Prérequis

- Ubuntu 20.04+ ou Debian
- Docker 20.10+
- Root access
- Connexion Internet (pour télécharger les outils)
- Minimum 2GB d'espace disque

### Installation sur Killercoda

```bash
# 1. Cloner le dépôt ou créer le répertoire
mkdir -p ~/secure-docker-project
cd ~/secure-docker-project

# 2. Télécharger le script (ou copier le contenu)
# Copier secure-docker.sh dans ce répertoire

# 3. Rendre le script exécutable
chmod +x secure-docker.sh

# 4. Vérifier les prérequis
./secure-docker.sh --help
```

---

## 💻 Utilisation

### Commandes Disponibles

```bash
# Afficher l'aide
./secure-docker.sh --help

# Audit initial (état AVANT sécurisation)
./secure-docker.sh --audit-only

# Appliquer les mesures de sécurité
./secure-docker.sh --apply

# Vérifier l'état APRÈS sécurisation
./secure-docker.sh --verify

# Générer le rapport comparatif
./secure-docker.sh --report

# Pipeline complet (recommandé)
./secure-docker.sh --all
```

### Workflow Complet

```bash
# Étape 1 : Exécuter le pipeline complet
sudo ./secure-docker.sh --all

# Étape 2 : Vérifier que les conteneurs sont actifs
docker ps

# Étape 3 : Accéder à l'application
# Frontend : http://localhost:3000
# Backend  : http://localhost:5000
# Credentials : admin / admin123

# Étape 4 : Consulter les rapports
cat reports/security-report.txt
```

---

## 🧪 Tests et Validation

### Tests Automatiques Inclus

Le script effectue automatiquement :

✅ **Scan Trivy** : Détection des CVE CRITICAL/HIGH  
✅ **Hadolint** : Lint des Dockerfiles  
✅ **Docker Bench Security** : 100+ checks CIS  
✅ **npm audit** : Vulnérabilités des dépendances  
✅ **Headers HTTP** : Vérification via curl  
✅ **Configuration conteneurs** : Inspection docker (user, caps, read-only)  
✅ **Ports ouverts** : Scan nmap  

### Tests Manuels Recommandés

#### 1. Vérifier l'utilisateur non-root

```bash
docker exec secure-backend whoami
# Attendu : nodeuser (UID 1000)

docker exec secure-frontend whoami
# Attendu : nginx (UID 101)
```

#### 2. Tester le filesystem read-only

```bash
docker exec secure-backend touch /test.txt
# Attendu : "Read-only file system"
```

#### 3. Tester le rate limiting

```bash
for i in {1..10}; do curl -X POST http://localhost:5000/api/auth/login -d '{"username":"test","password":"test"}' -H "Content-Type: application/json"; done
# Attendu : "Too Many Requests" après 5 tentatives
```

#### 4. Tester l'authentification JWT

```bash
# Sans token
curl http://localhost:5000/api/protected
# Attendu : 401 Unauthorized

# Avec token valide (obtenu via /api/auth/login)
curl -H "Authorization: Bearer <TOKEN>" http://localhost:5000/api/protected
# Attendu : 200 OK
```

#### 5. Vérifier les headers HTTP

```bash
curl -I http://localhost:3000
# Attendu :
# X-Frame-Options: DENY
# X-Content-Type-Options: nosniff
# Content-Security-Policy: ...
```

#### 6. Tester la limitation de processus (fork bomb)

```bash
docker exec secure-backend sh -c ':(){ :|:& };:'
# Attendu : Blocage par pids_limit
```

#### 7. Vérifier les capabilities

```bash
docker inspect secure-backend | jq '.[0].HostConfig.CapDrop'
# Attendu : ["ALL"]
```

---

## 📊 Résultats Attendus

### Métriques AVANT → APRÈS

| **Métrique** | **Avant** | **Après** | **Amélioration** |
|--------------|-----------|-----------|------------------|
| Vulnérabilités CRITICAL (Trivy) | 15-25 | 0 | ✅ -100% |
| Vulnérabilités HIGH (Trivy) | 40-60 | <5 | ✅ -90%+ |
| Score Docker Bench Security | 30-50% | 85%+ | ✅ +40 pts |
| Headers de sécurité | 0/7 | 7/7 | ✅ 100% |
| Exécution root | ✅ Oui (UID 0) | ❌ Non (UID 1000) | ✅ Conforme |
| Capabilities | 14+ | 0 | ✅ Drop ALL |
| Filesystem writable | ✅ Oui | ❌ Non | ✅ Read-only |
| Ports exposés | 5+ | 2 | ✅ Minimisé |
| Secrets dans images | 2-3 | 0 | ✅ Éliminé |

### Exemple de Rapport

```
================================================================================
RAPPORT DE SÉCURISATION DOCKER
================================================================================

--- VULNÉRABILITÉS TRIVY (Frontend) ---
AVANT - CRITICAL: 18, HIGH: 45
APRÈS - CRITICAL: 0, HIGH: 2

--- VULNÉRABILITÉS TRIVY (Backend) ---
AVANT - CRITICAL: 12, HIGH: 38
APRÈS - CRITICAL: 0, HIGH: 1

--- CONFIGURATION DES CONTENEURS ---
Backend:
  User: "1000:1000"
  ReadonlyRootfs: true
  CapDrop: ["ALL"]
  SecurityOpt: ["no-new-privileges:true"]
  Memory: 536870912 (512M)
  PidsLimit: 100

--- HEADERS HTTP (Frontend) ---
✅ X-Frame-Options: DENY
✅ X-Content-Type-Options: nosniff
✅ Content-Security-Policy: default-src 'self'...
✅ Referrer-Policy: strict-origin-when-cross-origin
```

---

## 📚 Références

### Standards et Bonnes Pratiques

- [CIS Docker Benchmark v1.6.0](https://www.cisecurity.org/benchmark/docker)
- [OWASP Top 10 2021](https://owasp.org/www-project-top-ten/)
- [OWASP Docker Security Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Docker_Security_Cheat_Sheet.html)
- [Docker Security Best Practices](https://docs.docker.com/develop/security-best-practices/)
- [NIST SP 800-190 Container Security](https://csrc.nist.gov/publications/detail/sp/800-190/final)

### Outils Utilisés

- [Trivy](https://github.com/aquasecurity/trivy) : Scanner de vulnérabilités
- [Hadolint](https://github.com/hadolint/hadolint) : Linter Dockerfile
- [Docker Bench Security](https://github.com/docker/docker-bench-security) : Audit CIS
- [Lynis](https://cisofy.com/lynis/) : Audit sécurité Linux
- [UFW](https://help.ubuntu.com/community/UFW) : Pare-feu simplifié

### Documentation Technique

- [Helmet.js](https://helmetjs.github.io/) : Headers HTTP Express
- [Express Rate Limit](https://express-rate-limit.mintlify.app/) : Rate limiting
- [Joi](https://joi.dev/) : Validation de schémas
- [bcrypt](https://www.npmjs.com/package/bcryptjs) : Hash de mots de passe
- [jsonwebtoken](https://www.npmjs.com/package/jsonwebtoken) : JWT

---

## 🤝 Contribution

Ce projet est à des fins éducatives et de démonstration.

Pour améliorer le script :

1. Fork le projet
2. Créer une branche feature (`git checkout -b feature/amélioration`)
3. Commit les changements (`git commit -m 'Ajout de...'`)
4. Push vers la branche (`git push origin feature/amélioration`)
5. Ouvrir une Pull Request

---

## 📝 Licence

Projet académique - Usage libre pour l'éducation et la recherche

---

## 👨‍💻 Auteur

Projet DevSecOps - Sécurisation Docker  
Date : 2024

---

## 🆘 Support

Pour toute question ou problème :

1. Consulter les logs : `docker-compose logs`
2. Vérifier les rapports dans `./reports/`
3. Relancer en mode debug : `bash -x ./secure-docker.sh --all`

---

**⚠️ IMPORTANT** : Ce projet est destiné à un environnement de test (Killercoda). Pour une utilisation en production, des adaptations supplémentaires sont nécessaires (certificats SSL, base de données réelle, monitoring, etc.).
