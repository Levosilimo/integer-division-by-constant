FROM debian@sha256:99c0b25c46d0214d5a2091092e7908907dcaecd6a962cde0ac700acee222b6f3
RUN apt-get -qq update >/dev/null && \
    apt-get -qq install -y --no-install-recommends python3 binutils gcc libc6-dev binutils-aarch64-linux-gnu >/dev/null && \
    rm -rf /var/lib/apt/lists/*
WORKDIR /scan
