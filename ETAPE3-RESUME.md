# ✅ ÉTAPE 3 : Fichiers Générés par le Script

## 🎯 Structure Complète Générée Automatiquement

Le script `secure-docker.sh` génère **deux versions complètes** pour démonstration AVANT/APRÈS :

```
app/
├── vuln/           # 🔴 Version VOLONTAIREMENT vulnérable (21 défauts)
│   ├── backend/    # Node.js avec SQL injection, secrets faibles
│   ├── frontend/   # React avec secret Stripe exposé
│   └── docker-compose.yml
│
└── secure/         # 🟢 Version SÉCURISÉE (43 mesures)
    ├── backend/    # Express + JWT + bcrypt + Joi + rate-limit
    ├── frontend/   # Vite + nginx-unprivileged + headers sécurité
    ├── secrets/    # Docker secrets (chmod 400)
    ├── .env        # Configuration (chmod 600)
    └── docker-compose.yml  # Hardening complet
```

## 📋 43 Mesures de Sécurité Implémentées

### Conteneurs (10 mesures)
1. User non-root (UID 10001/101)
2. Filesystem read-only + tmpfs
3. cap_drop: [ALL]
4. no-new-privileges
5. AppArmor (si disponible)
6. Limite mémoire (256M/128M)
7. Limite CPU (0.5)
8. Limite PIDs (100/50)
9. ulimits (nofile, core)
10. Init process (tini)

### Réseau (3 mesures)
11. Backend sur réseau interne isolé
12. Frontend seul port publié (8080)
13. Reverse proxy Nginx vers backend

### Images (8 mesures)
14-15. Build multi-stage (backend + frontend)
16. Images Alpine minimales
17. Suppression npm/yarn du backend
18. .dockerignore complet
19. Pas de sources dans images finales
20. apk upgrade (correctifs)
21. HEALTHCHECK actif

### Authentification (6 mesures)
22. JWT sécurisé (≥32 chars, 15min, HS256)
23. bcrypt cost 12
24. Requêtes SQL paramétrées
25. Validation Joi stricte
26. Hash factice (timing-safe)
27. Logs masqués (pino redact)

### API (5 mesures)
28. Rate limiting global (100/min)
29. Rate limiting auth (5/min)
30. CORS restrictif (whitelist)
31. Helmet (11 headers)
32. Body limité (10KB)

### Headers HTTP (6 mesures)
33. Content-Security-Policy
34. X-Frame-Options: DENY
35. X-Content-Type-Options: nosniff
36. Referrer-Policy
37. Strict-Transport-Security
38. Permissions-Policy

### Secrets (3 mesures)
39. openssl rand -base64 48
40. Docker secrets (montage fichier)
41. chmod 400 sur jwt_secret

### Logs (2 mesures)
42. Logs JSON structurés (pino)
43. Erreurs génériques (pas de stack au client)

## 📊 Résultats Attendus AVANT → APRÈS

| Métrique | Vulnérable | Sécurisé | Gain |
|----------|------------|----------|------|
| CVE CRITICAL | 20-30 | 0-2 | **-95%** |
| CVE HIGH | 50-80 | 0-5 | **-90%** |
| Secrets exposés | 1 | 0 | **-100%** |
| Docker Bench | 30-40% | 85-95% | **+50 pts** |
| Headers sécurité | 0/6 | 6/6 | **100%** |
| User root | Oui | Non | ✅ |
| Capabilities | 14+ | 0 | **-100%** |
| FS writable | Oui | Non | ✅ |
| Ports exposés | 3 | 1 | **-66%** |
| Taille backend | 1.1 GB | 95 MB | **-91%** |
| Taille frontend | 1.3 GB | 45 MB | **-96%** |

## 🧪 5 Commandes de Vérification Essentielles

```bash
# 1. User non-root
docker exec demo-secure-backend id
# → uid=10001(app) gid=10001(app)

# 2. Filesystem read-only
docker exec demo-secure-backend touch /test.txt
# → Read-only file system

# 3. Capabilities
docker inspect demo-secure-backend | jq '.[0].HostConfig.CapDrop'
# → ["ALL"]

# 4. Headers HTTP
curl -sI http://localhost:8080/ | grep -iE "x-frame|csp|nosniff"
# → 3+ headers

# 5. Trivy clean
trivy image --severity CRITICAL demo-secure-backend:1.0
# → 0 vulnérabilités
```

## 🚀 Exécution sur Killercoda

```bash
# 1 commande pour tout générer
sudo ./secure-docker.sh --all

# Durée : 8-12 minutes
# Résultat : Rapport complet + 2 versions déployées
```

## 📄 Fichiers Clés Générés

### Version Vulnérable (app/vuln/)
- **Dockerfile backend** : Root, image complète, port debug
- **server.js** : SQL injection, CORS ouvert, pas de rate-limit
- **Dockerfile frontend** : Mono-stage, sources dans l'image
- **App.jsx** : Secret Stripe hardcodé

### Version Sécurisée (app/secure/)
- **Dockerfile backend** : Multi-stage, Alpine, UID 10001, npm supprimé
- **server.js** : 300 lignes avec JWT, bcrypt, Joi, Helmet, pino
- **Dockerfile frontend** : Vite build → nginx-unprivileged
- **nginx.conf** : Headers sécurité, reverse proxy, tmpfs
- **docker-compose.yml** : x-hardening avec 15 directives
- **secrets/jwt_secret** : openssl rand (chmod 400)
- **.env** : CORS, LOG_LEVEL, digests images (chmod 600)

## 📈 Conformité

✅ **CIS Docker Benchmark v1.6** : 25+ règles  
✅ **OWASP Top 10 2021** : 10/10 catégories  
✅ **Docker Security Cheat Sheet** : Toutes recommandations  
✅ **NIST SP 800-190** : Container Security

## 🔄 Prochaines Étapes

- **Étape 4** : Procédure de test complète (20+ tests d'attaque)
- **Étape 5** : Rapport technique rédigé (10 sections)

---

**Script prêt pour validation académique et déploiement Killercoda !** 🎉
