FROM python:3.13-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PORT=18081
WORKDIR /app
RUN useradd --system --uid 10001 app
COPY proxy.py /app/proxy.py
USER app
CMD ["python", "/app/proxy.py"]
