# Minecraft Fabric Server für k3s mit SFTP

Dieses Projekt enthält alle nötigen Kubernetes-Manifeste für einen Minecraft Fabric Server mit separatem SFTP-Server für Mods/Plugins.

## 📁 Projektstruktur

```
minecraft-k3s/
├── k8s/
│   ├── pvc.yaml            # Shared PersistentVolumeClaim
│   ├── statefulset.yaml    # Minecraft Fabric Server
│   ├── service.yaml        # Service für Minecraft
│   ├── sftp-deployment.yaml # Separater SFTP Server
│   ├── sftp-service.yaml   # Service für SFTP
│   ├── kustomization.yaml  # Kustomize Konfiguration
│   ├── .env                # Credentials (nicht in Git!)
│   └── .env.example        # Beispiel für .env Datei
├── manage.sh               # Management Script
├── .gitignore              # Git Ignore-Liste
└── README.md               # Diese Datei
```

## 🏗️ Architektur

Dieses Setup verwendet eine **getrennte Architektur** für maximale Verfügbarkeit:

- **Minecraft Server**: Läuft als StatefulSet (`minecraft-fabric-0`)
- **SFTP Server**: Läuft als separates Deployment (`minecraft-sftp-xxx`)
- **Shared Storage**: Beide teilen sich das gleiche PersistentVolumeClaim (`minecraft-data`)

**Vorteil**: Wenn der Minecraft-Server crasht, läuft SFTP weiter! Du kannst dann:
- Logs lesen
- Fehlerhafte Mods entfernen
- Configs anpassen
- Den Server reparieren

## 🚀 Deployment

### 1. .env Datei erstellen

**WICHTIG:** Kopiere `k8s/.env.example` nach `k8s/.env` und passe die Werte an:

```bash
cp k8s/.env.example k8s/.env
```

Bearbeite dann die `k8s/.env` Datei mit deinen eigenen Zugangsdaten:

```bash
# k8s/.env
SFTP_USERNAME=dein-username
SFTP_PASSWORD=dein-sicheres-passwort
RCON_PASSWORD=dein-rcon-passwort
```

**Hinweis:** Die `k8s/.env` Datei wird **nicht** in Git committet (siehe `.gitignore`).

### 2. Optional: Minecraft Version anpassen

In `k8s/statefulset.yaml` kannst du die Minecraft-Version ändern:

```yaml
- name: VERSION
  value: "1.21.10"  # Deine gewünschte Version
```

### 3. Namespace erstellen

```bash
# Namespace erstellen
kubectl create namespace minecraft
```

### 4. Mit Kustomize deployen

```bash
# Alle Manifeste mit Kustomize anwenden
kubectl apply -k k8s/

# Status prüfen
kubectl get pods -n minecraft
kubectl get svc minecraft -n minecraft
```

**Alternativ: Ohne Kustomize**

```bash
# Secret manuell aus .env erstellen
kubectl create secret generic minecraft-credentials \
  --from-env-file=k8s/.env \
  -n minecraft

# Manifeste anwenden
kubectl apply -f k8s/statefulset.yaml -f k8s/service.yaml
```

### 5. Warten bis der Server bereit ist

```bash
# Pod-Logs verfolgen
kubectl logs -f minecraft-fabric-0 -c minecraft -n minecraft

# Warte bis du siehst: "Done! For help, type "help""
```

## 🎮 Zugriff

### Minecraft Server

```bash
# IP-Adresse des Services ermitteln
kubectl get svc minecraft -n minecraft

# Verbinde dich mit:
# <EXTERNAL-IP>:25565
```

### SFTP Zugriff

Der SFTP-Server läuft **unabhängig** vom Minecraft-Server und ist auch bei Minecraft-Crashes erreichbar!

```bash
# SFTP Service IP ermitteln
kubectl get svc minecraft-sftp -n minecraft

# Mit SFTP-Client verbinden
sftp -P 2222 <dein-username>@<EXTERNAL-IP>

# Oder mit FileZilla / WinSCP:
# Host: <EXTERNAL-IP>
# Port: 2222
# Protocol: SFTP
# Username: <aus k8s/.env>
# Password: <aus k8s/.env>
```

### Verzeichnisstruktur auf SFTP

```
/home/mcadmin/minecraft/
├── mods/                # Fabric Mods hier ablegen
├── config/              # Mod-Konfigurationen
├── world/               # Welt-Daten
├── server.properties    # Server-Konfiguration
├── banned-players.json
├── ops.json
└── whitelist.json
```

## 📦 Mods installieren

### Via SFTP

1. Verbinde dich per SFTP
2. Navigiere zu `minecraft/mods/`
3. Lade deine `.jar` Dateien hoch
4. Server neu starten:

```bash
kubectl rollout restart statefulset minecraft-fabric -n minecraft
```

### Via kubectl cp

```bash
# Einzelne Mod kopieren
kubectl cp ./fabric-api.jar minecraft-fabric-0:/data/mods/ -c minecraft -n minecraft

# Ganzes Verzeichnis kopieren
kubectl cp ./mods/ minecraft-fabric-0:/data/mods/ -c minecraft -n minecraft
```

### Automatisch beim Start

In `k8s/statefulset.yaml` kannst du die `MODS` Environment-Variable aktivieren:

```yaml
- name: MODS
  value: "https://cdn.modrinth.com/data/P7dR8mSH/versions/fabric-api.jar,https://..."
```

## 🔧 Verwaltung

### Server neu starten

```bash
kubectl rollout restart statefulset minecraft-fabric -n minecraft
```

### Server-Logs ansehen

```bash
# Minecraft Live-Logs
kubectl logs -f minecraft-fabric-0 -n minecraft

# SFTP-Logs (separater Pod)
kubectl logs -f deployment/minecraft-sftp -n minecraft
```

### In Container einsteigen

```bash
# Minecraft Container
kubectl exec -it minecraft-fabric-0 -n minecraft -- bash

# SFTP Container (separater Pod)
kubectl exec -it deployment/minecraft-sftp -n minecraft -- sh
```

### RCON verwenden

```bash
# RCON-Client installieren (falls nicht vorhanden)
# Ubuntu/Debian: apt install mcrcon
# macOS: brew install mcrcon

# Verbinden
mcrcon -H <EXTERNAL-IP> -P 25575 -p minecraft

# Oder im Pod:
kubectl exec -it minecraft-fabric-0 -n minecraft -- rcon-cli
```

### Backup erstellen

```bash
# Backup des gesamten Volumes
kubectl exec minecraft-fabric-0 -n minecraft -- tar czf /tmp/backup.tar.gz -C /data .
kubectl cp minecraft-fabric-0:/tmp/backup.tar.gz ./backup-$(date +%Y%m%d).tar.gz -n minecraft

# Oder via SFTP (auch wenn Minecraft crashed!)
sftp -P 2222 <username>@<EXTERNAL-IP>
# Dann Verzeichnisse lokal herunterladen

# Oder direkt vom Host (k3s):
sudo tar czf ~/minecraft-backup-$(date +%Y%m%d).tar.gz -C /var/lib/rancher/k3s/storage/pvc-* .
```

## ⚙️ Konfiguration

### Ressourcen anpassen

In `k8s/statefulset.yaml`:

```yaml
resources:
  requests:
    memory: "4Gi"    # Mindestanforderung
    cpu: "1000m"     # 1 CPU-Core
  limits:
    memory: "6Gi"    # Maximum
    cpu: "3000m"     # 3 CPU-Cores
```

### Storage vergrößern

Um den Storage zu vergrößern:

1. **Erst ein Backup erstellen!**
2. In `k8s/pvc.yaml` die Storage-Größe anpassen:
   ```yaml
   resources:
     requests:
       storage: 50Gi  # Größe anpassen
   ```
3. Beide Pods stoppen und PVC neu erstellen:
   ```bash
   # Backup erstellen!
   kubectl cp minecraft-fabric-0:/data ./backup-$(date +%Y%m%d) -n minecraft

   # Pods und PVC löschen
   kubectl delete statefulset minecraft-fabric -n minecraft
   kubectl delete deployment minecraft-sftp -n minecraft
   kubectl delete pvc minecraft-data -n minecraft

   # Neu deployen und Daten zurückspielen
   kubectl apply -k k8s/
   # Warten bis Pod läuft, dann:
   kubectl cp ./backup-$(date +%Y%m%d) minecraft-fabric-0:/data -n minecraft
   ```

⚠️ **Achtung:** Dies löscht bestehende Daten! Vorher Backup machen!

## 🐛 Troubleshooting

### Pod startet nicht

```bash
# Pod-Status prüfen
kubectl describe pod minecraft-fabric-0 -n minecraft

# Events ansehen
kubectl get events -n minecraft --sort-by='.lastTimestamp'
```

### Server ist langsam

- Erhöhe `MEMORY` in `k8s/statefulset.yaml`
- Prüfe CPU-Auslastung: `kubectl top pod minecraft-fabric-0 -n minecraft`
- Logs auf Errors prüfen

### SFTP-Verbindung schlägt fehl

```bash
# SFTP Pod läuft?
kubectl get pods -n minecraft -l app=minecraft-sftp

# SFTP Logs prüfen
kubectl logs -f deployment/minecraft-sftp -n minecraft

# Port-Forwarding zum Testen
kubectl port-forward deployment/minecraft-sftp 2222:22 -n minecraft
sftp -P 2222 mcadmin@localhost
```

### Minecraft crashed, SFTP-Zugriff zum Debuggen

Das ist genau der Vorteil der getrennten Architektur:

```bash
# SFTP läuft noch, auch wenn Minecraft crashed
sftp -P 2222 <username>@<EXTERNAL-IP>

# Dann:
# - Logs ansehen: cd minecraft/logs && get latest.log
# - Fehlerhafte Mods entfernen: cd minecraft/mods && rm problem-mod.jar
# - Configs anpassen: cd minecraft/config
```

### Storage voll

```bash
# Verwendung prüfen
kubectl exec minecraft-fabric-0 -n minecraft -- df -h /data

# Alte Logs/Backups löschen (via SFTP oder kubectl)
kubectl exec minecraft-fabric-0 -n minecraft -- find /data/logs -name "*.log.gz" -mtime +7 -delete
```

## 📚 Weitere Informationen

- [itzg/minecraft-server Dokumentation](https://github.com/itzg/docker-minecraft-server)
- [Fabric Mod-Liste](https://modrinth.com/mods?f=categories%3Afabric)
- [k3s Dokumentation](https://docs.k3s.io/)

## 🔐 Sicherheitshinweise

### ⚠️ Wichtig: Server-Sicherheit

Dein Server ist mit LoadBalancer-Service **direkt aus dem Internet erreichbar** über alle konfigurierten Ports:
- Port 25565 (Minecraft)
- Port 2222 (SFTP)
- Port 25575 (RCON)

### Risiken ohne Firewall:

1. **Brute-Force-Angriffe** auf SFTP-Zugang
2. **RCON-Zugriff** bei schwachen Passwörtern
3. **DDoS-Angriffe** auf den Minecraft-Server
4. **Unerwünschte Spieler** können sich verbinden

### Empfohlene Sicherheitsmaßnahmen:

#### 1. Firewall einrichten

Limitiere den Zugriff auf bestimmte IP-Adressen (am Router oder mit Kubernetes NetworkPolicy):

```yaml
# Beispiel: network-policy.yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: minecraft-access
  namespace: minecraft
spec:
  podSelector:
    matchLabels:
      app: minecraft
  policyTypes:
  - Ingress
  ingress:
  - from:
    - ipBlock:
        cidr: DEINE_IP/32  # Nur deine IP erlauben
```

#### 2. Whitelist aktivieren

Nur bekannte Spieler zulassen:

```bash
kubectl exec -it minecraft-fabric-0 -c minecraft -n minecraft -- rcon-cli "whitelist on"
kubectl exec -it minecraft-fabric-0 -c minecraft -n minecraft -- rcon-cli "whitelist add DeinUsername"
```

#### 3. Stärkere Passwörter verwenden

- **SFTP:** Ändere `SFTP_PASSWORD` in `k8s/.env`
- **RCON:** Ändere `RCON_PASSWORD` in `k8s/.env`

Beispiel für starke Passwörter in `k8s/.env`:
```bash
SFTP_USERNAME=dein-username
SFTP_PASSWORD=DeInSiChErEsP@ssw0rd!2024
RCON_PASSWORD=AnDeResSiChErEsP@ssw0rd!2024
```

#### 4. VPN nutzen (empfohlen)

Greife nur über VPN auf den Server zu:
- **Tailscale** (einfach, kostenlos für private Nutzung)
- **WireGuard** (flexibel, selbst gehostet)
- **OpenVPN** (etabliert, umfangreich)

Mit VPN kannst du den Service-Type von `LoadBalancer` auf `ClusterIP` ändern und nur über VPN zugreifen.

#### 5. Fail2Ban für SFTP

Schütze SFTP vor Brute-Force-Angriffen durch automatisches Blocken nach fehlgeschlagenen Login-Versuchen.

### Grundlegende Sicherheits-Checkliste:

- ✅ Ändere die Standard-Passwörter in `k8s/.env`
- ✅ Verwende starke Passwörter für SFTP und RCON
- ✅ Aktiviere Whitelist für Minecraft
- ✅ Betreibe den Server nicht direkt im Internet ohne Firewall
- ✅ Regelmäßige Backups erstellen
- ✅ Halte die Container-Images aktuell
- ✅ Überwache die Logs auf verdächtige Aktivitäten

## 📝 Lizenz

Dieses Setup ist unter [CC0 1.0 Universal (Public Domain)](LICENSE) lizenziert und damit frei verwendbar.

Minecraft selbst unterliegt den Mojang-Lizenzbedingungen.
