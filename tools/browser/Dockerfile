# Headless browser for the lab lead: Microsoft's Playwright image (Python + Chromium), v1.64.1-noble by digest.
# Not a service: tools/browser/browse runs it per use, on tasmania's own network and DNS (lab names, tailnet, internet).
FROM mcr.microsoft.com/playwright/python@sha256:330d401ae23c905896a0c26c66c36fc971b621519e7b11b435a8328d7bf6e031
RUN pip install --no-cache-dir --break-system-packages playwright==1.64.1
COPY browse.py /opt/browse.py
