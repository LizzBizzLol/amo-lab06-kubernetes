FROM python:3.11-slim

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY main.py .

ARG MODEL_VERSION=v1.0
ARG FAULT_MODE=none
ENV MODEL_VERSION=${MODEL_VERSION} FAULT_MODE=${FAULT_MODE}

EXPOSE 8000

CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
