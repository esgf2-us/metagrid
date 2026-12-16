# Detect container runtime (Docker or Podman)
if command -v docker &> /dev/null && docker ps &> /dev/null 2>&1; then
    CONTAINER_CMD="docker"
elif command -v podman &> /dev/null; then
    CONTAINER_CMD="podman"
else
    echo "Error: Neither Docker nor Podman is available or running."
    echo "Please install Docker or Podman and ensure the service is running."
    exit 1
fi

echo "Using container runtime: $CONTAINER_CMD"

# Function to check if required dependencies are installed
function checkDependency() {
    local cmd=$1
    local name=$2
    local install_url=$3

    if ! command -v "$cmd" &> /dev/null; then
        echo "X $name is not installed."
        echo "   Install: $install_url"
        return 1
    else
        echo "✓ $name is installed"
        return 0
    fi
}

# Function to check all minikube dependencies
function checkMinikubeDependencies() {
    echo "Checking minikube dependencies..."
    echo ""

    local all_ok=true

    checkDependency "minikube" "Minikube" "https://minikube.sigs.k8s.io/docs/start/" || all_ok=false
    checkDependency "kubectl" "kubectl" "https://kubernetes.io/docs/tasks/tools/" || all_ok=false
    checkDependency "helm" "Helm" "https://helm.sh/docs/intro/install/" || all_ok=false

    echo ""

    if [ "$all_ok" = false ]; then
        echo "X Missing required dependencies. Please install them before proceeding."
        return 1
    fi

    # Check if minikube is running
    if minikube status &> /dev/null; then
        echo "✓ Minikube cluster is running"
    else
        echo "⚠ Minikube cluster is not running (will be started during deployment)"
    fi

    echo ""
    echo "All dependencies are satisfied!"
    return 0
}

# Constants
LOCAL_COMPOSE="-f docker-compose.yml"
PROD_COMPOSE="-f docker-compose.yml -f docker-compose.prod.yml"
KEYCLOAK_COMPOSE="-f docker-compose.keycloak.yml"
GLOBUS_COMPOSE="-f docker-compose.globus.yml"
KEYCLOAK_PROD_OVERLAY="-f docker-compose.keycloak.prod.yml"
LOCAL_OVERLAY="-f docker-compose-local-overlay.yml"
PROD_OVERLAY="-f docker-compose-prod-overlay.yml"

# Note: set -e removed to prevent script from exiting on non-critical errors
# Individual functions handle errors appropriately

#Custom functions
function startProductionService() {
    clear
    echo "Choose authentication method:"
    echo "1 Globus - default"
    echo "2 Keycloak"
    echo "3 None"
    read -r auth_choice

    # Default to 1 (Globus) if no value is entered
    if [ -z "$auth_choice" ]; then
        auth_choice=1
    fi

    case $auth_choice in
    1)
        echo "Starting Metagrid production deployment with Globus"
        $CONTAINER_CMD compose $PROD_COMPOSE $PROD_OVERLAY $GLOBUS_COMPOSE up --build -d
        echo "Command used:"
        echo "$CONTAINER_CMD compose $PROD_COMPOSE $PROD_OVERLAY $GLOBUS_COMPOSE up --build -d"
        ;;
    2)
        echo "Starting Metagrid production deployment with Keycloak"
        $CONTAINER_CMD compose $PROD_COMPOSE $KEYCLOAK_COMPOSE $KEYCLOAK_PROD_OVERLAY $PROD_OVERLAY --profile keycloak up --build -d
        echo "Command used:"
        echo "$CONTAINER_CMD compose $PROD_COMPOSE $KEYCLOAK_COMPOSE $KEYCLOAK_PROD_OVERLAY $PROD_OVERLAY --profile keycloak up --build -d"
        ;;
    3)
        echo "Starting Metagrid production deployment with no auth"
        $CONTAINER_CMD compose $PROD_COMPOSE $PROD_OVERLAY up --build -d
        echo "Command used:"
        echo "$CONTAINER_CMD compose $PROD_COMPOSE $PROD_OVERLAY up --build -d"
        ;;
    *)
        echo "Invalid choice. Please select 1, 2, or 3."
        startProductionService
        return
        ;;
    esac
}

function startLocalService() {
    clear
    echo "Choose local deployment auth method:"
    echo "1 Globus - default"
    echo "2 Keycloak"
    echo "3 None"
    read -r auth_choice

    # Default to 1 (Globus) if no value is entered
    if [ -z "$auth_choice" ]; then
        auth_choice=1
    fi

    case $auth_choice in
    1)
        echo "Starting Metagrid with Globus auth"
        $CONTAINER_CMD compose $LOCAL_COMPOSE $LOCAL_OVERLAY $GLOBUS_COMPOSE --profile docs up --build -d
        echo "Command used:"
        echo "$CONTAINER_CMD compose $LOCAL_COMPOSE $LOCAL_OVERLAY $GLOBUS_COMPOSE --profile docs up --build -d"
        ;;
    2)
        echo "Starting Metagrid with Keycloak auth"
        $CONTAINER_CMD compose $LOCAL_COMPOSE $KEYCLOAK_COMPOSE $LOCAL_OVERLAY  --profile keycloak --profile docs up --build -d
        echo "Command used:"
        echo "$CONTAINER_CMD compose $LOCAL_COMPOSE $KEYCLOAK_COMPOSE $LOCAL_OVERLAY --profile keycloak --profile docs up --build -d"
        ;;
    3)
        echo "Starting Metagrid with no auth"
        $CONTAINER_CMD compose $LOCAL_COMPOSE $LOCAL_OVERLAY --profile docs up --build -d
        echo "Command used:"
        echo "$CONTAINER_CMD compose $LOCAL_COMPOSE $LOCAL_OVERLAY --profile docs up --build -d"
        ;;
    *)
        echo "Invalid choice. Please select 1, 2, or 3."
        startLocalService
        ;;
    esac
}

function stopDockerContainers() {
    echo "Stopping Metagrid"
    $CONTAINER_CMD compose --profile "*" down --remove-orphans
}

function toggleLocalContainers() {
    clear
    echo "Start / Stop Local Development:"
    echo "1 Docker Compose (Local Dev) - default"
    echo "2 Minikube (Kubernetes Test)"
    echo "3 Back to Main Menu"
    read -r dev_choice

    # Default to option 1 if no value is entered
    if [ -z "$dev_choice" ]; then
        dev_choice=1
    fi

    case $dev_choice in
    1)
        # If frontend container is up, stop all services
        if $CONTAINER_CMD ps -a --format '{{.Names}}' | grep "react"; then
            stopDockerContainers
        else
            # Otherwise stop any remaining services and start them up again
            startLocalService
        fi
        ;;
    2)
        echo ""
        echo "Checking minikube deployment status..."

        # Save current context
        ORIGINAL_CONTEXT=$(kubectl config current-context 2>/dev/null || echo "")

        # Check if minikube context exists
        if ! kubectl config get-contexts minikube &>/dev/null; then
            echo "No minikube context found - minikube hasn't been started yet."
            echo "Starting new deployment (this will start minikube automatically)..."
            echo ""
            testMinikubeDeployment
        else
            # Switch to minikube context
            if ! kubectl config use-context minikube &>/dev/null; then
                echo "Failed to switch to minikube context"
                return 1
            fi

            # Check if deployment exists
            if helm list -n default 2>/dev/null | grep -q "metagrid-test"; then
                echo ""
                echo "=========================================="
                echo " Minikube deployment found - cleaning up"
                echo "=========================================="
                echo ""
                cleanupMinikubeDeploymentQuiet
                echo ""
                echo "Cleanup complete! Run again to redeploy."
                read -p "Press Enter to continue..."
            else
                echo "No deployment found - starting new deployment..."
                echo ""
                testMinikubeDeployment
            fi
        fi

        # Restore original context
        if [ -n "$ORIGINAL_CONTEXT" ] && [ "$ORIGINAL_CONTEXT" != "minikube" ]; then
            kubectl config use-context "$ORIGINAL_CONTEXT" 2>/dev/null || true
        fi
        ;;
    3)
        return 0
        ;;
    *)
        echo "Invalid choice. Please select 1, 2, or 3."
        toggleLocalContainers
        ;;
    esac
}

function installPackagesForLocalDev() {
    clear
    pip install -r backend/requirements/local.txt
    pnpm install --dir frontend
    echo "Packages installed"
}

# New function: refresh Postgres collation version and reindex the database.
# Supports local and production compose sets and optionally creates a SQL backup first.
function refreshPostgresCollation() {
    clear
    echo "Refresh Postgres collation version and reindex database."
    echo "Choose environment to run this against:"
    echo "1 Local (default)"
    echo "2 Production"
    read -r env_choice

    if [ -z "$env_choice" ]; then
        env_choice=1
    fi

    if [ "$env_choice" = "1" ]; then
        COMPOSE="$LOCAL_COMPOSE $LOCAL_OVERLAY"
        ENV_NAME="local"
    elif [ "$env_choice" = "2" ]; then
        COMPOSE="$PROD_COMPOSE $PROD_OVERLAY"
        ENV_NAME="production"
    else
        echo "Invalid choice. Aborting."
        return 1
    fi

    echo
    echo "Target environment: $ENV_NAME"
    echo "This will run the following SQL against the 'postgres' database:"
    echo "  ALTER DATABASE postgres REFRESH COLLATION VERSION;"
    echo "  REINDEX DATABASE postgres;"
    echo
    echo "It is recommended to create a backup first. Create backup? (y/N)"
    read -r do_backup

    if [ "$do_backup" = "y" ] || [ "$do_backup" = "Y" ]; then
        default_file="metagrid_${ENV_NAME}_backup_$(date +%Y%m%d_%H%M%S).sql"
        read -r -p "Enter backup filename (default: $default_file): " backup_file
        if [ -z "$backup_file" ]; then
            backup_file="$default_file"
        fi
        backup_dir="./db_backups"
        mkdir -p "$backup_dir"

        echo "Ensuring postgres container is running for backup..."
        if ! $CONTAINER_CMD compose $COMPOSE up -d postgres; then
            echo "Failed to start postgres container in $ENV_NAME compose. Aborting backup."
            return 1
        fi

        backup_path="$backup_dir/$backup_file"
        echo "Creating SQL backup to: $backup_path"
        # Run pg_dumpall inside container and redirect to host file
        if $CONTAINER_CMD compose $COMPOSE exec -T postgres pg_dumpall -U postgres > "$backup_path"; then
            echo "Backup created at $backup_path"
        else
            echo "Backup failed. Check postgres logs:"
            echo "  $CONTAINER_CMD compose $COMPOSE logs postgres"
            return 1
        fi
    fi

    echo
    echo "Proceed with refreshing collation version and reindex? (y/N)"
    read -r confirm
    if [ "$confirm" != "y" ] && [ "$confirm" != "Y" ]; then
        echo "Operation cancelled."
        return 0
    fi

    echo "Ensuring postgres container is running..."
    if ! $CONTAINER_CMD compose $COMPOSE up -d postgres; then
        echo "Failed to start postgres container for $ENV_NAME. Aborting."
        return 1
    fi

    echo "Executing collation refresh and reindex inside the postgres container..."
    if $CONTAINER_CMD compose $COMPOSE exec -T postgres bash -lc \
        "psql -U postgres -d postgres -c \"ALTER DATABASE postgres REFRESH COLLATION VERSION;\" && \
         psql -U postgres -d postgres -c \"REINDEX DATABASE postgres;\""; then
        echo "Collation refreshed and database reindexed successfully for $ENV_NAME."
    else
        echo "Operation failed. Check postgres container logs for details:"
        echo "  $CONTAINER_CMD compose $COMPOSE logs postgres"
        return 1
    fi
}

function runMigrations() {
    clear
    echo "Choose environment:"
    echo "1 Local"
    echo "2 Production"
    read -r env_choice

    case $env_choice in
    1)
        stopDockerContainers
        $CONTAINER_CMD compose $LOCAL_COMPOSE $LOCAL_OVERLAY run --rm django python manage.py migrate
        stopDockerContainers
        ;;
    2)
        stopDockerContainers
        $CONTAINER_CMD compose $PROD_COMPOSE $PROD_OVERLAY run --rm django python manage.py migrate
        stopDockerContainers
        ;;
    *)
        echo "Invalid choice. Please select 1 or 2."
        runMigrations
        ;;
    esac
}

function updateProjectTable() {
    clear
    echo "Choose environment:"
    echo "1 Local"
    echo "2 Production"
    read -r env_choice

    case $env_choice in
    1)
        stopDockerContainers
        $CONTAINER_CMD compose $LOCAL_COMPOSE $LOCAL_OVERLAY build django
        $CONTAINER_CMD compose $LOCAL_COMPOSE $LOCAL_OVERLAY run --rm django python manage.py migrate --fake projects 0001_initial
        $CONTAINER_CMD compose $LOCAL_COMPOSE $LOCAL_OVERLAY run --rm django python manage.py migrate projects
        stopDockerContainers
        ;;
    2)
        stopDockerContainers
        $CONTAINER_CMD compose $PROD_COMPOSE $PROD_OVERLAY build django
        $CONTAINER_CMD compose $PROD_COMPOSE $PROD_OVERLAY run --rm django python manage.py migrate --fake projects 0001_initial
        $CONTAINER_CMD compose $PROD_COMPOSE $PROD_OVERLAY run --rm django python manage.py migrate projects
        stopDockerContainers
        ;;
    *)
        echo "Invalid choice. Please select 1 or 2."
        updateProjectTable
        ;;
    esac
}

function runPreCommit() {
    clear
    pre-commit run --all-files
}

function runBackendTests() {
    clear
    stopDockerContainers
    if ! $CONTAINER_CMD compose $LOCAL_COMPOSE $LOCAL_OVERLAY --profile docs run --rm django pytest; then
        echo "Some backend tests failed!"
        stopDockerContainers
        return 1
    fi
    stopDockerContainers
    return 0
}

function runFrontendTests() {
    clear
    cd frontend
    if ! pnpm test; then
        echo "Some frontend tests failed!"
        cd ..
        return 1
    fi
    cd ..
    return 0
}

function configureProduction() {
    clear
    ./configHelper.sh
}

function updateVersion() {
    clear
    read -p "Enter the new version number (e.g., v1.0.0): " new_version

    # Remove 'v' prefix for package.json version
    package_version=${new_version#v}

    # Update package.json
    jq --arg new_version "$package_version" '.version = $new_version' frontend/package.json > tmp.$$.json && mv tmp.$$.json frontend/package.json
    echo "Updated package.json to version $package_version"

    # Update helm/Chart.yaml
    sed -i '' "s/^appVersion:.*/appVersion: \"$new_version\"/" helm/Chart.yaml
    echo "Updated helm/Chart.yaml appVersion to $new_version"
    sed -i '' "s/\(.*--version\).*/\1 $new_version/g" helm/README.md
    echo "Updated helm/README.md version to $new_version"

    # Update helm/helmfile.yaml
    sed -i '' "11s/^  version:.*/  version: \"$package_version\"/" helm/deploy/helmfile.yaml
    echo "Updated helm/deploy/helmfile.yaml version to $package_version"

    # Create new changelog file
    changelog_file="frontend/public/changelog/$new_version.md"
    if [ -f "$changelog_file" ]; then
        echo "Warning: Changelog file for version $new_version already exists!"
    else
        touch "$changelog_file"
        echo "Created new changelog file: $changelog_file"
    fi

    # Update messageData.json
    if jq -e --arg new_version "$new_version" '.changelogVersions | index($new_version)' frontend/messageData.json > /dev/null; then
        echo "Version $new_version already exists in messageData.json"
    else
        jq --arg new_version "$new_version" '.changelogVersions |= [$new_version] + .' frontend/messageData.json > tmp.$$.json && mv tmp.$$.json frontend/messageData.json
        echo "Updated messageData.json with new version $new_version"
    fi
}

function testMinikubeDeployment() {
    clear
    echo "=========================================="
    echo " Minikube Helm Chart Test Deployment"
    echo "=========================================="
    echo ""

    # Save current kubectl context to restore later
    ORIGINAL_CONTEXT=$(kubectl config current-context 2>/dev/null || echo "")
    if [ -n "$ORIGINAL_CONTEXT" ]; then
        echo "Saving current kubectl context: $ORIGINAL_CONTEXT"
    fi

    # Check dependencies first
    if ! checkMinikubeDependencies; then
        return 1
    fi

    echo ""
    echo "This will:"
    echo "1. Build frontend and backend containers locally"
    echo "2. Start/ensure minikube cluster is running"
    echo "3. Load images into minikube"
    echo "4. Deploy Metagrid using Helm chart"
    echo "5. Wait for pods to be ready"
    echo ""

    # Step 1: Build containers
    echo ""
    echo "=========================================="
    echo "Step 1: Building containers..."
    echo "=========================================="

    # Detect current branch for tagging
    CURRENT_BRANCH=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "main")
    IMAGE_TAG="local-test-$(date +%s)"

    echo "Building with tag: $IMAGE_TAG"
    echo ""

    # Build frontend
    echo "Building frontend..."
    if ! $CONTAINER_CMD build -t metagrid-frontend:$IMAGE_TAG frontend/; then
        echo "Frontend build failed!"
        return 1
    fi
    echo "Frontend built"

    # Build backend
    echo "Building backend..."
    if ! $CONTAINER_CMD build -t metagrid-backend:$IMAGE_TAG backend/; then
        echo "Backend build failed!"
        return 1
    fi
    echo "Backend built"

    # Step 2: Start/check minikube
    echo ""
    echo "=========================================="
    echo "Step 2: Starting minikube cluster..."
    echo "=========================================="

    if minikube status &> /dev/null; then
        echo "Minikube is already running"
    else
        echo "Starting minikube..."
        if ! minikube start; then
            echo "Failed to start minikube!"
            return 1
        fi
        echo "Minikube started"
    fi

    # Ensure kubectl is using the minikube context
    echo "Switching kubectl context to minikube..."
    if ! kubectl config use-context minikube; then
        echo "Failed to switch to minikube context!"
        echo "Current context: $(kubectl config current-context)"
        return 1
    fi
    echo "Using kubectl context: $(kubectl config current-context)"

    # Step 3: Load images into minikube
    echo ""
    echo "=========================================="
    echo "Step 3: Loading images into minikube..."
    echo "=========================================="

    echo "Loading frontend image..."
    if ! minikube image load metagrid-frontend:$IMAGE_TAG; then
        echo "Failed to load frontend image!"
        return 1
    fi
    echo "Frontend image loaded"

    echo "Loading backend image..."
    if ! minikube image load metagrid-backend:$IMAGE_TAG; then
        echo "Failed to load backend image!"
        return 1
    fi
    echo "Backend image loaded"

    # Step 4: Deploy with Helm
    echo ""
    echo "=========================================="
    echo "Step 4: Deploying with Helm..."
    echo "=========================================="

    RELEASE_NAME="metagrid-test"
    NAMESPACE="default"

    # Uninstall previous test if exists
    if helm list -n $NAMESPACE | grep -q $RELEASE_NAME; then
        echo "Removing previous test deployment..."
        helm uninstall $RELEASE_NAME -n $NAMESPACE
        sleep 5
    fi

    echo "Installing Helm chart..."
    # Use test-specific values file for minikube configuration
    if ! helm install $RELEASE_NAME helm/ \
        -f helm/values-minikube-test.yaml \
        --set frontend.image.repository=metagrid-frontend \
        --set frontend.image.tag=$IMAGE_TAG \
        --set frontend.image.pullPolicy=Never \
        --set backend.image.repository=metagrid-backend \
        --set backend.image.tag=$IMAGE_TAG \
        --set backend.image.pullPolicy=Never \
        --namespace $NAMESPACE \
        --wait \
        --timeout 5m; then
        echo "Helm install failed!"
        echo ""
        echo "Checking pod status:"
        kubectl get pods -n $NAMESPACE
        echo ""
        echo "To debug, run:"
        echo "  kubectl get pods -n $NAMESPACE"
        echo "  kubectl describe pod <pod-name> -n $NAMESPACE"
        echo "  kubectl logs <pod-name> -n $NAMESPACE"
        return 1
    fi

    # Step 5: Verify deployment
    echo ""
    echo "=========================================="
    echo "Step 5: Verifying deployment..."
    echo "=========================================="

    echo "Pod status:"
    kubectl get pods -n $NAMESPACE

    echo ""
    echo "Service status:"
    kubectl get services -n $NAMESPACE

    echo ""
    echo "=========================================="
    echo " Deployment successful!"
    echo "=========================================="
    echo ""
    echo "Opening the application in your browser..."
    echo "(This will create a tunnel and keep running until you close it)"
    echo ""

    # Automatically open the service using minikube service
    # This creates a tunnel to access the frontend service
    minikube service $RELEASE_NAME-frontend -n $NAMESPACE

    # Restore original kubectl context
    if [ -n "$ORIGINAL_CONTEXT" ] && [ "$ORIGINAL_CONTEXT" != "minikube" ]; then
        echo ""
        echo "Restoring kubectl context to: $ORIGINAL_CONTEXT"
        kubectl config use-context "$ORIGINAL_CONTEXT" 2>/dev/null || echo "Warning: Could not restore original context"
    fi
}

function startMinikube() {
    clear
    echo "=========================================="
    echo " Start Minikube"
    echo "=========================================="
    echo ""

    if minikube status &> /dev/null; then
        echo "Minikube is already running"
        minikube status
    else
        echo "Starting minikube..."
        if ! minikube start --memory=4096 --cpus=2; then
            echo "Failed to start minikube!"
            return 1
        fi
        echo ""
        echo "Minikube started successfully!"
    fi

    echo ""
    echo "Minikube IP: $(minikube ip)"
    echo "Dashboard: minikube dashboard"
}

function stopMinikube() {
    clear
    echo "=========================================="
    echo " Stop Minikube"
    echo "=========================================="
    echo ""

    if ! minikube status &> /dev/null; then
        echo "Minikube is not running."
        return 0
    fi

    echo "Stopping minikube cluster (keeps all data)..."
    if minikube stop; then
        echo "Minikube stopped successfully."
    else
        echo "Failed to stop minikube."
        return 1
    fi
}

function deleteMinikube() {
    clear
    echo "=========================================="
    echo " Delete Minikube Cluster"
    echo "=========================================="
    echo ""

    if ! minikube status &> /dev/null 2>&1; then
        echo "Minikube cluster does not exist."
        return 0
    fi

    echo "WARNING: This will DELETE the entire minikube cluster and all data!"
    echo "This action cannot be undone."
    echo ""
    read -p "Are you sure? Type 'DELETE' to confirm: " confirm
    if [ "$confirm" != "DELETE" ]; then
        echo "Cancelled."
        return 0
    fi

    echo "Deleting minikube cluster..."
    if minikube delete; then
        echo "Minikube cluster deleted successfully."
    else
        echo "Failed to delete minikube cluster."
        return 1
    fi
}

function cleanupMinikubeDeploymentQuiet() {
    # Cleanup without confirmation prompts (for toggle behavior)
    RELEASE_NAME="metagrid-test"
    NAMESPACE="default"

    echo "Step 1: Checking minikube status..."
    if ! minikube status &> /dev/null; then
        echo "Minikube is not running."
        return 0
    fi
    echo "Minikube is running"

    echo ""
    echo "Step 2: Checking for deployment..."
    if ! helm list -n $NAMESPACE 2>/dev/null | grep -q $RELEASE_NAME; then
        echo "No test deployment found."
        return 0
    fi
    echo "Found deployment: $RELEASE_NAME"

    echo ""
    echo "Step 3: Uninstalling Helm release..."
    if helm uninstall $RELEASE_NAME -n $NAMESPACE; then
        echo "Helm release uninstalled"
    else
        echo "Failed to uninstall"
        return 1
    fi

    echo ""
    echo "Step 4: Cleaning up test images..."
    TEST_IMAGES=$(minikube image ls 2>/dev/null | grep "local-test" || true)
    if [ -z "$TEST_IMAGES" ]; then
        echo "No test images to remove"
    else
        echo "Removing $(echo "$TEST_IMAGES" | wc -l) test image(s)..."
        echo "$TEST_IMAGES" | while read -r image; do
            if [ -n "$image" ]; then
                echo "  Removing: $image"
                minikube image rm "$image" 2>/dev/null || true
            fi
        done
        echo "Test images removed"
    fi
}

function cleanupMinikubeDeployment() {
    clear
    echo "=========================================="
    echo " Minikube Deployment Cleanup"
    echo "=========================================="
    echo ""

    # Save current kubectl context to restore later
    ORIGINAL_CONTEXT=$(kubectl config current-context 2>/dev/null || echo "")
    if [ -n "$ORIGINAL_CONTEXT" ]; then
        echo "Saving current kubectl context: $ORIGINAL_CONTEXT"
    fi

    # Check if minikube is running
    if ! minikube status &> /dev/null; then
        echo "Minikube is not running. Nothing to clean up."
        return 0
    fi

    # Ensure kubectl is using the minikube context
    echo "Switching kubectl context to minikube..."
    if ! kubectl config use-context minikube; then
        echo "Warning: Failed to switch to minikube context!"
        echo "Current context: $(kubectl config current-context)"
        return 1
    fi

    RELEASE_NAME="metagrid-test"
    NAMESPACE="default"

    # Check if the helm release exists
    if ! helm list -n $NAMESPACE | grep -q $RELEASE_NAME; then
        echo "No test deployment found (helm release '$RELEASE_NAME' not installed)."
    else
        echo "Found helm release: $RELEASE_NAME"
        echo "Uninstalling helm release..."
        helm uninstall $RELEASE_NAME -n $NAMESPACE
        echo "Deployment uninstalled"
    fi

    echo ""
    echo "Checking for test images in minikube..."

    # List test images
    TEST_IMAGES=$(minikube image ls 2>/dev/null | grep "local-test" || true)

    if [ -z "$TEST_IMAGES" ]; then
        echo "No test images found."
    else
        echo "Found test images - removing..."
        # Remove each test image
        echo "$TEST_IMAGES" | while read -r image; do
            if [ -n "$image" ]; then
                echo "Removing: $image"
                minikube image rm "$image" 2>/dev/null || true
            fi
        done
        echo "Test images removed"
    fi

    echo ""
    echo "Cleanup complete!"

    # Restore original kubectl context
    if [ -n "$ORIGINAL_CONTEXT" ] && [ "$ORIGINAL_CONTEXT" != "minikube" ]; then
        echo ""
        echo "Restoring kubectl context to: $ORIGINAL_CONTEXT"
        kubectl config use-context "$ORIGINAL_CONTEXT" 2>/dev/null || echo "Warning: Could not restore original context"
    fi
}

# Main Menu
function mainMenu() {
    clear
    echo "Main Menu Options:"
    echo "1 Start Metagrid - Production"
    echo "2 Stop Metagrid Containers"
    echo "3 Start / Stop Local Dev Containers"
    echo "4 Run pre-commit and tests"
    echo "5 Developer Actions"
    echo "6 Exit"
    read option
    if [ -z $option ]; then
        clear
        echo "Please enter a number corresponding to the menu item."
        mainMenu
    else
        if [ "$option" = "1" ]; then
            startProductionService
            return 0
        elif [ "$option" = "2" ]; then
            stopDockerContainers
            mainMenu
        elif [ "$option" = "3" ]; then
            toggleLocalContainers
            return 0
        elif [ "$option" = "4" ]; then
            clear
            runPreCommit && runBackendTests && runFrontendTests && echo "All tests passed!" || echo "Some tests failed!"
            return 0
        elif [ "$option" = "5" ]; then
            clear
            devActionsMenu
        elif [ "$option" = "6" ]; then
            clear
            return 0
        else
            clear
            echo "You entered: $option"
            echo "Please enter a number from 1 to 6"
            mainMenu
        fi
    fi
}

#Container Menu
function devActionsMenu() {
    echo "Local Dev Actions:"
    echo "1 Run pre-commit"
    echo "2 Test Backend"
    echo "3 Test Frontend"
    echo "4 Run Migrations"
    echo "5 Update Project Table"
    echo "6 Refresh Postgres Collation & Reindex"
    echo "7 Install Packages for Local Dev"
    echo "8 Configure Production"
    echo "9 Update Version"
    echo "10 Start Minikube Cluster"
    echo "11 Stop Minikube Cluster"
    echo "12 Delete Minikube Cluster"
    echo "13 Back to Main Menu"
    read option
    if [ -z $option ]; then
        clear
        echo "Please enter a number corresponding to the menu item."
        devActionsMenu
    else
        if [ "$option" = "1" ]; then
            runPreCommit
            return 0
        elif [ "$option" = "2" ]; then
            runBackendTests
            return 0
        elif [ "$option" = "3" ]; then
            runFrontendTests
            return 0
        elif [ "$option" = "4" ]; then
            runMigrations
            return 0
        elif [ "$option" = "5" ]; then
            updateProjectTable
            return 0
        elif [ "$option" = "6" ]; then
            refreshPostgresCollation
            return 0
        elif [ "$option" = "7" ]; then
            installPackagesForLocalDev
            return 0
        elif [ "$option" = "8" ]; then
            configureProduction
            return 0
        elif [ "$option" = "9" ]; then
            updateVersion
            return 0
        elif [ "$option" = "10" ]; then
            startMinikube
            return 0
        elif [ "$option" = "11" ]; then
            stopMinikube
            return 0
        elif [ "$option" = "12" ]; then
            deleteMinikube
            return 0
        elif [ "$option" = "13" ]; then
            clear
            mainMenu
        else
            clear
            echo "You entered: $option"
            echo "Please enter a number from 1 to 13"
            devActionsMenu
        fi
    fi
}

clear
mainMenu
