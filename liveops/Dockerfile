# Patch Day Live Ops backend: Python stdlib + the psql client (read-only stats).
FROM python:3.12-alpine
RUN apk add --no-cache postgresql16-client
COPY server.py /app/server.py
CMD ["python", "-u", "/app/server.py"]
