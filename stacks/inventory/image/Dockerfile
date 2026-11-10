# alpine:3.24.3 by digest + dmidecode, lscpu, python3.
FROM alpine@sha256:be2656061b536c1883c4034790e21d0a09c5aaaf51968b89368a3c0371ea2c9a
RUN apk add --no-cache dmidecode util-linux-misc python3
COPY inventory.py /opt/inventory.py
CMD ["python3", "/opt/inventory.py", "--every", "3600"]
