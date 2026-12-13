FROM python:3.12-slim-bookworm
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
WORKDIR /app
COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt && useradd --uid 10001 --create-home stockroom
COPY app.py db.py ./
COPY templates/ templates/
COPY static/ static/
USER stockroom
EXPOSE 8080
CMD ["sh", "-c", "exec gunicorn --no-control-socket --bind 0.0.0.0:${PORT:-8080} --workers 1 --threads 4 --timeout 45 --access-logfile - app:app"]
