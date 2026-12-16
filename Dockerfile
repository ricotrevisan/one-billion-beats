ARG DEBIAN_VERSION=trixie-20261123-slim
FROM docker.io/hexpm/elixir:1.20.5-erlang-29.1.3-debian-${DEBIAN_VERSION} AS builder

WORKDIR /app
ENV MIX_ENV=prod
RUN mix local.hex --force && mix local.rebar --force

COPY mix.exs mix.lock ./
COPY config/config.exs config/
RUN mix deps.get --only prod --check-locked && mix deps.compile

COPY lib lib
COPY priv priv
RUN mix compile --warnings-as-errors
COPY config/runtime.exs config/
RUN mix release

FROM docker.io/debian:${DEBIAN_VERSION}
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl libncurses6 libstdc++6 openssl util-linux \
    && rm -rf /var/lib/apt/lists/* \
    && install -d -m 0700 -o nobody -g nogroup /data

ENV LANG=C.UTF-8 RELEASE_DISTRIBUTION=none RELEASE_TMP=/tmp \
    BEATS_DATA_DIR=/data PORT=3000
WORKDIR /app
COPY --from=builder /app/_build/prod/rel/beats ./
USER nobody
EXPOSE 3000
# Keep the directory locked for the lifetime of the single writer.
CMD ["sh", "-c", "exec flock -n -F \"$BEATS_DATA_DIR\" /app/bin/beats start"]
