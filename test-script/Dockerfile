FROM alpine:latest

# Tools used by the tests
RUN apk add --no-cache \
    mariadb-client \
    postgresql-client \
    redis \
    curl \
    bash

# Test script
COPY run-tests.sh /run-tests.sh

# Default command
CMD ["bash", "/run-tests.sh"]