FROM nginx/nginx-unprivileged:1.31-alpine@sha256:49e1d0154e09907c0042c8ac6c48b760c3f1a36d0859bbe29be7738134d794b8
# nginx rebuilds its tag weeks after Alpine ships a fix.
# Upgrading here takes the fix on the next nightly build.
USER root
RUN apk upgrade --no-cache
# The upstream image runs as uid 101, so nginx needs no root.
USER 101
