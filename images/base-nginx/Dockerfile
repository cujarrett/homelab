FROM nginx:1.31-alpine@sha256:15306c4d74667b1bc983f3683fd35331b2eceb1325c860df6905b568b3a0ebbb
# nginx rebuilds its tag weeks after Alpine ships a fix.
# Upgrading here takes the fix on the next nightly build.
RUN apk upgrade --no-cache
