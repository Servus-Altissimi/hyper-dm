FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl lib32gcc-s1 lib32stdc++6 libcurl3t64-gnutls procps zlib1g
RUN useradd -m game && install -d -o game /game
USER game
RUN mkdir ~/steamcmd ~/.steam && curl -sSL https://steamcdn-a.akamaihd.net/client/installer/steamcmd_linux.tar.gz | tar xz -C ~/steamcmd
COPY start.sh /start.sh
CMD ["bash", "/start.sh"]
