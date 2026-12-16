#!/bin/sh
set -e

# If BACKEND_SERVICE is not set, use a safe default that will fail gracefully
# In production with Ingress, these paths never reach nginx anyway
# In docker-compose, this image isn't used (build stage is used instead)
# In minikube testing, this should be set to the correct backend service
export BACKEND_SERVICE=${BACKEND_SERVICE:-"localhost:5000"}

# Substitute environment variables in nginx config template
envsubst '${BACKEND_SERVICE}' < /etc/nginx/conf.d/default.conf.template > /etc/nginx/conf.d/default.conf

# Start nginx
exec nginx -g 'daemon off;'
