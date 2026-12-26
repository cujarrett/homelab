FROM nginx/nginx-unprivileged:1.31-alpine@sha256:7ed6972cf804e680256d3dabe6e60e74eb47ea5ca385e9bb82e49d534cc9d6c5
# nginx rebuilds its tag weeks after Alpine ships a fix.
# Upgrading here takes the fix on the next nightly build.
USER root
RUN apk upgrade --no-cache
# The upstream image runs as uid 101, so nginx needs no root.
USER 101
