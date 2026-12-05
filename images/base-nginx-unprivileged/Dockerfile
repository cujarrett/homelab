FROM nginx/nginx-unprivileged:1.31-alpine@sha256:2f67b750ab262c5821e067286dd0dc1adaee0ee8418fbe4956e751ac614b668a
# nginx rebuilds its tag weeks after Alpine ships a fix.
# Upgrading here takes the fix on the next nightly build.
USER root
RUN apk upgrade --no-cache
# The upstream image runs as uid 101, so nginx needs no root.
USER 101
