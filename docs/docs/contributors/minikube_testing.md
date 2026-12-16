# Testing Helm Deployments with Minikube

This guide explains how to test Metagrid Helm chart deployments locally using Minikube before deploying to production environments.

## Overview

The `manage_metagrid.sh` script includes a minikube testing feature that allows you to:

- Build container images locally
- Deploy the full Helm chart to a local Kubernetes cluster
- Verify that all configuration, templates, and deployment settings work correctly
- Test the deployment process without affecting production systems

## Prerequisites

Before using the minikube testing feature, you need to have the following tools installed:

### Required Dependencies

1. **Docker or Podman** - Container runtime (already required for local development)
2. **Minikube** - Local Kubernetes cluster
   - Install: [https://minikube.sigs.k8s.io/docs/start/](https://minikube.sigs.k8s.io/docs/start/)
   - Verify: `minikube version`

3. **kubectl** - Kubernetes command-line tool
   - Install: [https://kubernetes.io/docs/tasks/tools/](https://kubernetes.io/docs/tasks/tools/)
   - Verify: `kubectl version --client`

4. **Helm** - Kubernetes package manager
   - Install: [https://helm.sh/docs/intro/install/](https://helm.sh/docs/intro/install/)
   - Verify: `helm version`

### macOS Installation

```bash
# Using Homebrew
brew install minikube kubectl helm

# Start minikube (first time)
minikube start
```

### Linux Installation

```bash
# Minikube
curl -LO https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
sudo install minikube-linux-amd64 /usr/local/bin/minikube

# kubectl
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl

# Helm
curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
```

## Using the Minikube Test Feature

### Via manage_metagrid.sh Script

1. Run the management script:
   ```bash
   ./manage_metagrid.sh
   ```

2. Select option `3` (Start / Stop Local Development)

3. Select option `2` (Minikube - Kubernetes Test)
   - Or just press Enter for Docker Compose (default)

4. **Toggle behavior**: 
   - If no deployment exists → Starts deployment
   - If deployment exists → Cleans up deployment

5. The script will automatically:
   - Check that all required dependencies are installed
   - Build frontend and backend containers with a local test tag
   - Start minikube if it's not already running
   - Load the built images into minikube
   - Deploy using Helm with test configuration
   - Wait for all pods to be ready
   - Display deployment status and helpful commands

### What Gets Tested

The minikube deployment tests:

- ✓ Helm chart syntax and template rendering
- ✓ Kubernetes resource definitions (Deployments, Services, ConfigMaps, etc.)
- ✓ Image pull policies and container configurations
- ✓ Pod startup and readiness
- ✓ Service networking and DNS resolution within the cluster
- ✓ Configuration value substitution
- ✓ Resource requests and limits
- ✓ **Frontend-to-backend communication via Kubernetes service DNS**
- ✓ **Nginx proxy configuration with environment variable substitution**
- ✓ **API request routing from frontend to backend**

### Test Configuration

The test deployment uses the following settings:

- **Namespace**: `default`
- **Release Name**: `metagrid-test`
- **Image Tag**: `local-test-<timestamp>`
- **Image Pull Policy**: `Never` (uses locally loaded images)
- **Test Credentials**: Placeholder values for Globus authentication
- **Backend Service**: Auto-configured as `metagrid-test-backend:5000` via environment variable

## Accessing the Deployed Application

The script **automatically opens the application in your browser** after a successful deployment using `minikube service`. This creates a tunnel from your local machine to the minikube cluster.

The tunnel will remain active in your terminal - you'll see output like:
```
|-----------|--------------------------|-------------|---------------------------|
| NAMESPACE |           NAME           | TARGET PORT |            URL            |
|-----------|--------------------------|-------------|---------------------------|
| default   | metagrid-test-frontend   |        8080 | http://127.0.0.1:54321    |
|-----------|--------------------------|-------------|---------------------------|
```

**To stop the tunnel:** Press `Ctrl+C` in the terminal

**To reopen later:**
```bash
minikube service metagrid-test-frontend -n default
```

### How Frontend-Backend Communication Works

The frontend container's nginx is configured to proxy API requests to the backend service:
- Frontend receives requests at `/api/`, `/proxy/`, `/dj-rest-auth/`, etc.
- Nginx proxies these to the backend service using Kubernetes service DNS
- The backend service name is automatically set via environment variable: `{{ release-name }}-backend:5000`

This approach provides:
- **Service Communication Testing**: Validates that services can discover and communicate with each other via Kubernetes DNS
- **Network Path Validation**: Tests the full network path from frontend to backend
- **No Impact on Production**: In production, Ingress routes these paths directly to the backend, so the nginx proxy rules are never used
- **No Impact on Docker Compose**: Docker Compose uses the `build` stage (not `prod`), so the nginx config isn't used at all

## Debugging Failed Deployments

If the deployment fails, use these commands to investigate:

### Check Pod Status
```bash
kubectl get pods -n default
```

### Describe a Pod (see events and configuration)
```bash
kubectl describe pod <pod-name> -n default
```

### View Pod Logs
```bash
# Frontend logs
kubectl logs -l app.kubernetes.io/name=metagrid-frontend -n default

# Backend logs
kubectl logs -l app.kubernetes.io/name=metagrid-backend -n default

# Specific pod
kubectl logs <pod-name> -n default
```

### Check Events
```bash
kubectl get events -n default --sort-by=.lastTimestamp
```

### Verify Services
```bash
kubectl get services -n default
```

## Managing the Minikube Deployment

### Toggle Deployment (Like Docker Compose)

**Main Menu → Option 3 → Option 2 (Minikube)**

The behavior toggles automatically:
- **First run**: Builds images, deploys to minikube, opens in browser
- **Second run**: Cleans up deployment and removes test images
- **Third run**: Deploys again (fresh start)

This matches the Docker Compose behavior for a consistent workflow.

### Manual Cleanup

If you need to manually clean up without toggling, use **Developer Actions → View logs/cleanup options**

## Managing Minikube Cluster

Advanced minikube cluster management is available in **Developer Actions (Option 5)**:

### Option 10: Start Minikube Cluster
- Starts minikube with 4GB RAM and 2 CPUs
- Shows status and IP address
- Safe to run if already started (shows current status)

### Option 11: Stop Minikube Cluster
- Stops the minikube cluster (keeps all data)
- Useful to free resources when not testing

### Option 12: Delete Minikube Cluster
- **WARNING**: Completely deletes the cluster and all data
- Requires typing "DELETE" to confirm
- Use this to start fresh or reclaim disk space

### Manual Cleanup

If you prefer manual cleanup:

```bash
# Uninstall the test deployment
helm uninstall metagrid-test -n default

# Remove test images (optional)
minikube image ls | grep local-test
minikube image rm metagrid-frontend:local-test-<timestamp>
minikube image rm metagrid-backend:local-test-<timestamp>

# Stop minikube (optional - keeps cluster state)
minikube stop

# Delete entire cluster (optional - removes everything)
minikube delete
```

## Common Issues

### Service Unavailable / Backend Not Responding

**Problem**: Frontend loads but shows "Service Unavailable" or API requests fail  
**Solutions**:
1. Check if backend pod is running: `kubectl get pods -n default`
2. Check backend logs: `kubectl logs -l app.kubernetes.io/component=backend -n default`
3. Verify the backend allows requests from the frontend service name:
   ```bash
   kubectl get pod <backend-pod-name> -n default -o jsonpath='{.spec.containers[0].env[?(@.name=="DJANGO_ALLOWED_HOSTS")].value}'
   ```
   Should include `127.0.0.1` and the backend service name (e.g., `metagrid-test-backend`)

### Projects Not Showing

**Problem**: Custom projects from projects.json don't appear in dropdown  
**Solution**: STAC projects require `stacUrl` to be configured. The minikube test script sets this automatically, but if deploying manually, ensure you set `--set stacUrl="<your-stac-api-url>"`

### Minikube Won't Start

**Problem**: `minikube start` fails  
**Solutions**:
- Ensure Docker/Podman is running
- Try: `minikube delete` then `minikube start`
- Check system resources (minikube needs ~2GB RAM)

### Image Pull Errors

**Problem**: Pods fail with `ImagePullBackOff`
**Solution**: The script uses `pullPolicy: Never` to use locally loaded images. If you see this error, verify images were loaded:
```bash
minikube image ls | grep metagrid
```

### Pods Stuck in Pending

**Problem**: Pods remain in `Pending` state
**Solutions**:
- Check for resource constraints: `kubectl describe pod <pod-name>`
- Increase minikube resources: `minikube start --memory=4096 --cpus=2`

### Helm Install Timeout

**Problem**: Helm install times out waiting for pods
**Solution**: Increase timeout or check pod logs:
```bash
helm install metagrid-test helm/ --timeout 10m ...
```

## Best Practices

1. **Test Before Production**: Always test Helm chart changes with minikube before deploying to staging or production
2. **Clean Between Tests**: Uninstall previous test deployments to ensure a clean state
3. **Review Changes**: After modifying Helm templates, test both fresh installs and upgrades
4. **Check All Resources**: Verify not just that pods start, but that all ConfigMaps, Secrets, and Services are correct
5. **Test Upgrades**: Use `helm upgrade` to test the upgrade path from previous versions

## Integration with CI/CD

The minikube testing approach mirrors what happens in the GitHub Actions CI pipeline (see `.github/workflows/containers.yml`). Testing locally before pushing helps catch issues earlier in the development cycle.

## Related Documentation

- [Helm Chart Documentation](../users/k8s/quickstart.md)
- [Getting Started for Local Development](getting_started_local.md)
- [Backend Development](backend_development.md)
- [Frontend Development](frontend_development.md)

## Support

If you encounter issues with minikube testing:

1. Check this documentation for common solutions
2. Review the [Minikube documentation](https://minikube.sigs.k8s.io/docs/)
3. Open an issue on the project GitHub repository
