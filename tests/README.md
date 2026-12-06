# 🧪 Tests de Sécurité - Secure Docker Project

## 📋 Scripts Disponibles

Ce répertoire contient deux scripts de test automatisés pour valider le projet de sécurisation Docker.

---

## 1. test-security.sh (Version Sécurisée)

**Objectif :** Valider les 43 mesures de sécurité implémentées

**Prérequis :**
- Conteneurs sécurisés actifs (`cd app/secure && docker compose up -d`)

**Exécution :**
```bash
./tests/test-security.sh
```

**Tests effectués : 44**

| Catégorie | Tests | Durée |
|-----------|-------|-------|
| Conteneurs | 10 | 2 min |
| Réseau | 3 | 30 sec |
| Images | 8 | 1 min |
| Authentification | 6 | 2 min |
| Protection API | 5 | 2 min |
| Headers HTTP | 7 | 30 sec |
| Secrets | 3 | 30 sec |
| Logs | 2 | 30 sec |

**Durée totale :** ~10 minutes

**Sortie attendue :**
```
Total de tests exécutés : 44
Tests réussis           : 43-44
Tests échoués           : 0-1
Taux de réussite        : 97.7-100%

✓✓✓ TOUS LES TESTS SONT PASSÉS ✓✓✓
```

---

## 2. test-vulnerabilities.sh (Version Vulnérable)

**Objectif :** Démontrer les 21 vulnérabilités intentionnelles de la version AVANT

**Prérequis :**
- Conteneurs vulnérables actifs (`cd app/vuln && docker compose up -d`)
- Attendre 15 secondes après le démarrage

**Exécution :**
```bash
./tests/test-vulnerabilities.sh
```

**Vulnérabilités détectées : 21**

| Catégorie | Vulnérabilités | Criticité |
|-----------|----------------|-----------|
| Conteneurs | 5 | CRITICAL |
| Secrets | 2 | CRITICAL |
| Injection | 4 | CRITICAL |
| Authentification | 4 | HIGH |
| Réseau | 3 | MEDIUM |
| Validation | 2 | HIGH |
| Headers | 1 | MEDIUM |

**Durée totale :** ~5 minutes

**Sortie attendue :**
```
Total de vulnérabilités détectées : 19-21 / 21

⚠️  SYSTÈME HAUTEMENT VULNÉRABLE ⚠️

Comparaison :
  Version vulnérable : 19 vulnérabilités
  Version sécurisée  : 0 vulnérabilité (43 mesures actives)
```

---

## 🚀 Workflow Complet sur Killercoda

### Étape 1 : Génération et Déploiement (10 min)

```bash
cd ~/secure-docker-project
sudo ./secure-docker.sh --all
```

### Étape 2 : Tests Version Sécurisée (10 min)

```bash
./tests/test-security.sh
```

### Étape 3 : Tests Version Vulnérable (15 min)

```bash
# Arrêter version sécurisée
cd app/secure && docker compose down

# Démarrer version vulnérable
cd ../vuln && docker compose up -d
sleep 15

# Lancer tests
cd ../..
./tests/test-vulnerabilities.sh
```

### Étape 4 : Redémarrer Version Sécurisée (5 min)

```bash
cd app/vuln && docker compose down
cd ../secure && docker compose up -d
sleep 30
```

---

## 📊 Résultats Attendus

### Métriques Clés

| Métrique | Vulnérable | Sécurisé | Amélioration |
|----------|------------|----------|--------------|
| **CVE CRITICAL** | 20-30 | 0-2 | **-95%** |
| **CVE HIGH** | 50-80 | 0-5 | **-90%** |
| **Secrets exposés** | 1-2 | 0 | **-100%** |
| **Headers sécurité** | 0/6 | 6/6 | **+100%** |
| **User root** | UID 0 | UID 10001 | ✅ |
| **Filesystem writable** | Oui | Non | ✅ |
| **Capabilities** | 14+ | 0 | **-100%** |
| **Ports exposés** | 3 | 1 | **-66%** |
| **Docker Bench** | 35-45% | 85-95% | **+50 pts** |

### Tests Automatisés

| Script | Tests | Passés | Échoués | Taux |
|--------|-------|--------|---------|------|
| test-security.sh | 44 | 43-44 | 0-1 | 97-100% |
| test-vulnerabilities.sh | 21 | 19-21 | 0-2 | 90-100% |

---

## ✅ Checklist de Validation

**Après exécution des tests, vérifier :**

### Version Sécurisée (test-security.sh)

- [ ] Conteneurs actifs (2/2)
- [ ] User non-root (UID 10001/101)
- [ ] Filesystem read-only
- [ ] Capabilities dropped (ALL)
- [ ] no-new-privileges actif
- [ ] Limites CPU/RAM/PIDs
- [ ] Fork bomb bloquée
- [ ] Backend sur réseau interne
- [ ] Frontend seul port publié
- [ ] npm/yarn supprimés
- [ ] Pas de sources dans images
- [ ] HEALTHCHECK actif
- [ ] Multi-stage build
- [ ] Trivy : 0 CRITICAL
- [ ] Hadolint sans erreurs
- [ ] Validation Joi active
- [ ] JWT avec expiration 15min
- [ ] bcrypt cost 12
- [ ] SQL paramétré
- [ ] Rate limiting (5/min auth)
- [ ] CORS restrictif
- [ ] Helmet headers
- [ ] Body limité 10KB
- [ ] CSP présent
- [ ] X-Frame-Options: DENY
- [ ] nosniff actif
- [ ] Referrer-Policy ok
- [ ] HSTS présent
- [ ] Permissions-Policy restrictif
- [ ] Server tokens masqués
- [ ] JWT absent env vars
- [ ] Secrets montés (/run/secrets)
- [ ] Trivy secrets = 0
- [ ] Logs JSON structurés
- [ ] Données masquées (pino redact)

### Version Vulnérable (test-vulnerabilities.sh)

- [ ] Root (UID 0)
- [ ] Filesystem writable
- [ ] Pas de limite mémoire
- [ ] Port debug 9229 exposé
- [ ] Image >500MB
- [ ] Secret JWT faible (8 chars)
- [ ] Secret Stripe hardcodé
- [ ] SQL Injection réussie
- [ ] Stack trace exposée
- [ ] SQL exposé
- [ ] Mots de passe en clair
- [ ] Auth optionnelle
- [ ] JWT sans expiration
- [ ] CORS ouvert (*)
- [ ] Pas de rate limiting
- [ ] 3 ports exposés
- [ ] XSS accepté
- [ ] Payload >1MB accepté
- [ ] Headers absents

---

## 🔧 Dépannage

### Problème : "Conteneur non actif"

```bash
# Vérifier l'état
docker ps -a

# Redémarrer
cd app/secure  # ou app/vuln
docker compose down
docker compose up -d
sleep 30
```

### Problème : "Ports déjà utilisés"

```bash
# Identifier le processus
sudo lsof -i :8080
sudo lsof -i :3000

# Arrêter tous les conteneurs
docker stop $(docker ps -aq)
```

### Problème : "Tests échouent"

```bash
# Vérifier les logs
docker logs demo-secure-backend
docker logs demo-secure-frontend

# Vérifier la santé
docker ps --format "{{.Names}} {{.Status}}"

# Réexécuter le build
cd app/secure
docker compose build --no-cache
docker compose up -d
```

### Problème : "Trivy timeout"

```bash
export TRIVY_TIMEOUT=10m
trivy image demo-secure-backend:1.0
```

### Problème : "jq non trouvé"

```bash
sudo apt-get update
sudo apt-get install -y jq
```

---

## 📚 Documentation Complète

Pour plus de détails, consulter :

- **`ETAPE4-PROCEDURE-TESTS.md`** : Procédure complète (600+ lignes)
- **`reports/security-report.txt`** : Rapport automatique
- **`GUIDE-KILLERCODA.md`** : Guide pas-à-pas Killercoda

---

## 🎓 Conformité

Ces tests valident la conformité avec :

✅ **CIS Docker Benchmark v1.6** : 25+ règles (sections 2.x, 4.x, 5.x)  
✅ **OWASP Top 10 2021** : 10/10 catégories  
✅ **Docker Security Cheat Sheet** : Toutes recommandations  
✅ **NIST SP 800-190** : Container Security guidelines  

---

## 📧 Support

Pour toute question ou problème :

1. Consulter les logs : `docker logs <container>`
2. Vérifier la documentation : `ETAPE4-PROCEDURE-TESTS.md`
3. Relancer en verbose : `bash -x tests/test-security.sh`

---

**🎉 Scripts prêts pour validation académique sur Killercoda !**
