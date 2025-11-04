# Multi-stage build for optimized image size
# Using Alpine for minimal size (5MB base vs 45MB for slim)
FROM python:3.9-alpine as builder

WORKDIR /app

# Install build dependencies (Alpine uses apk instead of apt)
RUN apk add --no-cache \
    gcc \
    musl-dev \
    linux-headers

# Copy requirements file
COPY requirements.txt .

# Install Python dependencies directly (no venv needed in container)
RUN pip install --no-cache-dir --upgrade pip && \
    pip install --no-cache-dir -r requirements.txt

# Final stage - minimal runtime image
FROM python:3.9-alpine

WORKDIR /app

# Install only runtime dependencies
RUN apk add --no-cache curl

# Copy installed packages from builder
COPY --from=builder /usr/local/lib/python3.9/site-packages /usr/local/lib/python3.9/site-packages
COPY --from=builder /usr/local/bin /usr/local/bin

# Set environment variables
ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1

# Copy application code (copy only what's needed, not entire context)
COPY *.py .
COPY requirements.txt .

# Create non-root user for security (Alpine uses adduser)
RUN adduser -D -u 1000 appuser && \
    chown -R appuser:appuser /app

# Switch to non-root user
USER appuser

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=40s --retries=3 \
    CMD curl -f http://localhost:8080/ || exit 1

# Expose application port
EXPOSE 8080

# Run the application
CMD ["python", "hello.py"]
