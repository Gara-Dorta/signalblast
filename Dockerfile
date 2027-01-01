# The images are pinned by digest so that builds are reproducible, dependabot keeps them up to date

###########################
# Build the wheel
###########################
# The wheel is the same for all platforms, so it is built once on the platform doing the build
FROM --platform=$BUILDPLATFORM python:3.15.3-slim-trixie@sha256:0f67aa500f18586fe4e9bb124c4431661e28e5254fddab76027fc8b8fc751b8a AS builder
COPY --from=ghcr.io/astral-sh/uv:0.11.14@sha256:1025398289b62de8269e70c45b91ffa37c373f38118d7da036fb8bb8efc85d97 /uv /bin/

# The git metadata is not in the build context, so hatch-vcs takes the version from here
ARG SIGNALBLAST_VERSION
ENV SETUPTOOLS_SCM_PRETEND_VERSION=$SIGNALBLAST_VERSION
# Commit timestamp, used instead of the current time so that the build is reproducible
ARG SOURCE_DATE_EPOCH

WORKDIR /build
COPY pyproject.toml uv.lock build-constraints.txt README.md LICENSE ./
COPY src ./src
# The dependencies are exported from uv.lock with their hashes, so the image gets the same versions as the lock file
RUN uv build --wheel --build-constraint build-constraints.txt --require-hashes --out-dir /build/dist && \
    uv export --locked --no-dev --no-emit-project --output-file /build/dist/requirements.txt

###########################
# Final image
###########################
FROM python:3.15.3-slim-trixie@sha256:0f67aa500f18586fe4e9bb124c4431661e28e5254fddab76027fc8b8fc751b8a

# useradd writes the current date to /etc/shadow, and pip the source timestamps to the .pyc files, unless this is set
ARG SOURCE_DATE_EPOCH

##########################
# Create non-root user
##########################
# --no-log-init avoids writing to lastlog and faillog
RUN useradd --create-home --no-log-init --shell /bin/bash --uid 1000 user
USER 1000
WORKDIR /home/user

###########################
# Install from wheel
###########################
# The wheel is mounted instead of copied so that it is not left in the image, and the system pip is used so the venv has no pip
RUN --mount=type=bind,from=builder,source=/build/dist,target=/tmp/dist \
    export PIP_NO_CACHE_DIR=1 PIP_DISABLE_PIP_VERSION_CHECK=1 && \
    python -m venv --without-pip .venv && \
    pip --python .venv/bin/python install --require-hashes --requirement /tmp/dist/requirements.txt && \
    pip --python .venv/bin/python install --no-deps /tmp/dist/*.whl

###########################
ENV SIGNALBLAST_DATA_DIR=/home/user/.local/share/signalblast

ENTRYPOINT ["/home/user/.venv/bin/signalblast"]

HEALTHCHECK --interval=8h --timeout=90s --start-period=1m --retries=3 CMD ["sh", "-c", "[ -z \"$SIGNALBLAST_HEALTHCHECK_RECEIVER\" ] || python -c \"import urllib.request; urllib.request.urlopen('http://localhost:${SIGNALBLAST_HEALTHCHECK_PORT:-15556}', timeout=60)\""]
