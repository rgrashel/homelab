# Caddy with the Route 53 DNS plugin (for the *.lab.shirelto.com certificate's DNS challenge). Base images by digest.
FROM caddy@sha256:3fddbec729442a56b942d4c9eaef1df80893dbf2cf5b86701bfae6aad1408eeb AS build
# caddy:2.11.9-builder
RUN xcaddy build v2.11.9 --with github.com/caddy-dns/route53@v1.6.2
FROM caddy@sha256:0c2243efcf437ab7f7a978f1027fcf0d4f9be8a75df27b1b3fbc5dbe0ffa8cf0
# caddy:2.11.9
COPY --from=build /usr/bin/caddy /usr/bin/caddy
