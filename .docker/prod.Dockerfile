ARG GVM_LIBS_VERSION=stable
ARG PG_MAJOR=19

FROM ghcr.io/greenbone/gvm-libs:${GVM_LIBS_VERSION} AS builder

# This will make apt-get install without question
ARG DEBIAN_FRONTEND=noninteractive
ARG PG_MAJOR

# PostgreSQL from apt.postgresql.org
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl gnupg \
    && . /etc/os-release \
    && curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc \
      | gpg --dearmor -o /usr/share/keyrings/postgresql.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/postgresql.gpg] https://apt.postgresql.org/pub/repos/apt ${VERSION_CODENAME}-pgdg main" \
      > /etc/apt/sources.list.d/pgdg.list

# Install
COPY . /source
WORKDIR /source

RUN sh /source/.github/install-dependencies.sh \
    /source/.github/build-dependencies.list \
    && apt-get install -y --no-install-recommends postgresql-server-dev-${PG_MAJOR} \
    && rm -rf /var/lib/apt/lists/*
RUN PATH="/usr/lib/postgresql/${PG_MAJOR}/bin:${PATH}" \
    && cmake -DCMAKE_BUILD_TYPE=Release -B/build /source \
    && DESTDIR=/install cmake --build /build -j$(nproc) -- install

FROM ghcr.io/greenbone/gvm-libs:${GVM_LIBS_VERSION}

ARG DEBIAN_FRONTEND=noninteractive
ARG PG_MAJOR

RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl gnupg \
    && . /etc/os-release \
    && curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc \
      | gpg --dearmor -o /usr/share/keyrings/postgresql.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/postgresql.gpg] https://apt.postgresql.org/pub/repos/apt ${VERSION_CODENAME}-pgdg main" \
      > /etc/apt/sources.list.d/pgdg.list

COPY --from=builder /install/ /
COPY .docker/start-postgresql.sh /usr/local/bin/start-postgresql
COPY .docker/entrypoint.sh /usr/local/bin/entrypoint

RUN --mount=type=bind,source=.github,target=/source/ \
    sh /source/install-dependencies.sh /source/runtime-dependencies.list \
    && apt-get install -y --no-install-recommends postgresql-${PG_MAJOR} postgresql-client-${PG_MAJOR} \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /home/postgres

RUN usermod -u 104 postgres && groupmod -g 106 postgres && \
    chown -R postgres:postgres /var/lib/postgresql && \
    chown -R postgres:postgres /var/run/postgresql && \
    chown -R postgres:postgres /var/log/postgresql && \
    chown -R postgres:postgres /etc/postgresql && \
    chmod 755 /usr/local/bin/start-postgresql /usr/local/bin/entrypoint

# Use fast shutdown mode
# See https://www.postgresql.org/docs/current/server-shutdown.html
STOPSIGNAL SIGINT

ENTRYPOINT [ "/usr/local/bin/entrypoint" ]

HEALTHCHECK --interval=5s --retries=3 --timeout=30s --start-period=240s CMD ["pg_isready", "-U", "gvmd", "-d", "gvmd"]

CMD ["/usr/local/bin/start-postgresql"]
