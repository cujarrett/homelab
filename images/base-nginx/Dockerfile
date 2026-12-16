FROM nginx:1.31-alpine@sha256:25a0ee122bb000ec1286aa01f6dd34c8e01fb1a2c730e723398c513093cdc2c8
# nginx rebuilds its tag weeks after Alpine ships a fix.
# Upgrading here takes the fix on the next nightly build.
RUN apk upgrade --no-cache
