#!/bin/bash
# Minecraft k3s Management Script

set -e

NAMESPACE="minecraft"
STATEFULSET="minecraft-fabric"
SFTP_DEPLOYMENT="minecraft-sftp"
POD="${STATEFULSET}-0"
K8S_DIR="k8s"

# Farben für Output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

function print_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

function print_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

function print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

function deploy() {
    print_info "Checking for .env file..."
    if [ ! -f ${K8S_DIR}/.env ]; then
        print_error ".env file not found!"
        print_info "Copy .env.example to .env and configure your credentials:"
        print_info "  cp ${K8S_DIR}/.env.example ${K8S_DIR}/.env"
        exit 1
    fi

    print_info "Creating namespace if not exists..."
    kubectl create namespace ${NAMESPACE} --dry-run=client -o yaml | kubectl apply -f -

    print_info "Deploying Minecraft Server with Kustomize..."
    kubectl apply -k ${K8S_DIR}/
    print_info "Deployment complete. Use './manage.sh status' to check progress."
}

function delete() {
    print_warn "This will delete the Minecraft server and SFTP (but keep the data)."
    read -p "Are you sure? (yes/no): " confirm
    if [ "$confirm" == "yes" ]; then
        kubectl delete service minecraft -n ${NAMESPACE} || true
        kubectl delete service ${SFTP_DEPLOYMENT} -n ${NAMESPACE} || true
        kubectl delete statefulset ${STATEFULSET} -n ${NAMESPACE} || true
        kubectl delete deployment ${SFTP_DEPLOYMENT} -n ${NAMESPACE} || true
        kubectl delete secret minecraft-credentials -n ${NAMESPACE} || true
        print_info "Server deleted. PVC still exists. Use './manage.sh delete-all' to remove data too."
    else
        print_info "Cancelled."
    fi
}

function delete_all() {
    print_error "This will delete EVERYTHING including all server data!"
    read -p "Are you ABSOLUTELY sure? Type 'DELETE' to confirm: " confirm
    if [ "$confirm" == "DELETE" ]; then
        kubectl delete -k ${K8S_DIR}/ || true
        kubectl delete pvc minecraft-data -n ${NAMESPACE} || true
        print_info "Everything deleted."
    else
        print_info "Cancelled."
    fi
}

function status() {
    print_info "Checking status..."
    echo ""
    echo "=== Pods ==="
    kubectl get pods -n ${NAMESPACE}
    echo ""
    echo "=== Services ==="
    kubectl get svc -n ${NAMESPACE}
    echo ""
    echo "=== PVC ==="
    kubectl get pvc -n ${NAMESPACE}
}

function logs() {
    print_info "Showing Minecraft logs (Ctrl+C to exit)..."
    kubectl logs -f ${POD} -n ${NAMESPACE}
}

function logs_sftp() {
    print_info "Showing SFTP logs..."
    SFTP_POD=$(kubectl get pod -n ${NAMESPACE} -l app=minecraft-sftp -o jsonpath='{.items[0].metadata.name}')
    if [ -z "$SFTP_POD" ]; then
        print_error "SFTP pod not found"
        exit 1
    fi
    kubectl logs -f ${SFTP_POD} -n ${NAMESPACE}
}

function restart() {
    print_info "Restarting Minecraft server..."
    kubectl rollout restart statefulset ${STATEFULSET} -n ${NAMESPACE}
    kubectl rollout status statefulset ${STATEFULSET} -n ${NAMESPACE}
    print_info "Restart complete."
}

function backup() {
    BACKUP_FILE="minecraft-backup-$(date +%Y%m%d-%H%M%S).tar.gz"
    print_info "Creating backup: ${BACKUP_FILE}"
    kubectl exec ${POD} -n ${NAMESPACE} -- tar czf /tmp/backup.tar.gz -C /data .
    kubectl cp ${POD}:/tmp/backup.tar.gz ./${BACKUP_FILE} -n ${NAMESPACE}
    kubectl exec ${POD} -n ${NAMESPACE} -- rm /tmp/backup.tar.gz
    print_info "Backup saved to: ${BACKUP_FILE}"
}

function shell() {
    print_info "Opening shell in Minecraft container..."
    kubectl exec -it ${POD} -n ${NAMESPACE} -- bash
}

function shell_sftp() {
    print_info "Opening shell in SFTP container..."
    SFTP_POD=$(kubectl get pod -n ${NAMESPACE} -l app=minecraft-sftp -o jsonpath='{.items[0].metadata.name}')
    if [ -z "$SFTP_POD" ]; then
        print_error "SFTP pod not found"
        exit 1
    fi
    kubectl exec -it ${SFTP_POD} -n ${NAMESPACE} -- sh
}

function rcon() {
    print_info "Connecting to RCON..."
    kubectl exec -it ${POD} -n ${NAMESPACE} -- rcon-cli
}

function info() {
    print_info "Getting connection info..."
    EXTERNAL_IP=$(kubectl get svc minecraft -n ${NAMESPACE} -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
    if [ -z "$EXTERNAL_IP" ]; then
        EXTERNAL_IP=$(kubectl get svc minecraft -n ${NAMESPACE} -o jsonpath='{.spec.clusterIP}')
        print_warn "No external IP found, using ClusterIP: ${EXTERNAL_IP}"
    fi

    echo ""
    echo "=== Connection Info ==="
    echo "Minecraft Server: ${EXTERNAL_IP}:25565"
    echo "SFTP Access:      sftp -P 2222 <username>@${EXTERNAL_IP}"
    echo "RCON:             ${EXTERNAL_IP}:25575"
    echo "Voice Chat:       ${EXTERNAL_IP}:24454 (UDP)"
    echo ""
}

function upload_mod() {
    if [ -z "$1" ]; then
        print_error "Usage: ./manage.sh upload-mod <path-to-mod.jar>"
        exit 1
    fi
    print_info "Uploading mod: $1"
    kubectl cp "$1" ${POD}:/data/mods/ -n ${NAMESPACE}
    print_info "Mod uploaded. Restart server to load it: ./manage.sh restart"
}

function usage() {
    cat << EOF
Minecraft k3s Management Script

Usage: ./manage.sh <command>

Commands:
  deploy          Deploy Minecraft server
  delete          Delete server (keeps data)
  delete-all      Delete everything including data
  status          Show status of all resources
  logs            Show Minecraft server logs
  logs-sftp       Show SFTP logs
  restart         Restart Minecraft server
  backup          Create backup of server data
  shell           Open bash shell in Minecraft container
  shell-sftp      Open shell in SFTP container
  rcon            Connect to RCON console
  info            Show connection information
  upload-mod      Upload a mod file
  help            Show this help

Examples:
  ./manage.sh deploy
  ./manage.sh logs
  ./manage.sh backup
  ./manage.sh upload-mod ./fabric-api.jar

EOF
}

# Main script
case "$1" in
    deploy)
        deploy
        ;;
    delete)
        delete
        ;;
    delete-all)
        delete_all
        ;;
    status)
        status
        ;;
    logs)
        logs
        ;;
    logs-sftp)
        logs_sftp
        ;;
    restart)
        restart
        ;;
    backup)
        backup
        ;;
    shell)
        shell
        ;;
    shell-sftp)
        shell_sftp
        ;;
    rcon)
        rcon
        ;;
    info)
        info
        ;;
    upload-mod)
        upload_mod "$2"
        ;;
    help|--help|-h)
        usage
        ;;
    *)
        print_error "Unknown command: $1"
        echo ""
        usage
        exit 1
        ;;
esac
