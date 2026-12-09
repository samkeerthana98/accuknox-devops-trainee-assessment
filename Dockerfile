FROM debian:bookworm-slim

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        fortune-mod \
        fortunes-min \
        cowsay \
        netcat-openbsd && \
    rm -rf /var/lib/apt/lists/*

# cowsay installs to /usr/games on Debian; link it into PATH
RUN ln -s /usr/games/cowsay /usr/local/bin/cowsay && \
    ln -s /usr/games/cowthink /usr/local/bin/cowthink && \
    ln -s /usr/games/fortune /usr/local/bin/fortune

WORKDIR /app

COPY wisecow.sh .

# Normalize CRLF -> LF (shebang breaks with \r)
RUN sed -i 's/\r$//' wisecow.sh && chmod +x wisecow.sh

EXPOSE 4499

CMD ["./wisecow.sh"]
