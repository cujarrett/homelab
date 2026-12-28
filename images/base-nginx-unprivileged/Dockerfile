FROM nginx/nginx-unprivileged:1.31-alpine@sha256:91ef99031c8597c197829080207d8c44cf057ec0f9bbd3b1bfe5824281b4900c
# nginx rebuilds its tag weeks after Alpine ships a fix.
# Upgrading here takes the fix on the next nightly build.
USER root
RUN apk upgrade --no-cache
# The upstream image runs as uid 101, so nginx needs no root.
USER 101
