FROM golang:1.21-alpine AS builder

# Set working directory
WORKDIR /app

# Copy go mod files
COPY ./src/go.mod ./

# Download dependencies (go.sum is optional)
RUN go mod download

# Copy source code
COPY ./src/ ./

# Build the application
RUN CGO_ENABLED=0 GOOS=linux go build -a -installsuffix cgo -o /app/deadroute .

# Final stage
FROM alpine:latest

# Install ca-certificates and openssl for random generation
RUN apk --no-cache add ca-certificates openssl

WORKDIR /app

# Copy the binary from builder
COPY --from=builder /app/deadroute .

# Copy flag file
COPY ./flag.txt /flag.txt

# Copy templates and static files
COPY ./src/views/templates/ ./src/views/templates/
COPY ./src/views/static/ ./src/views/static/

# Copy notes directory
COPY ./notes/ ./notes/

# Copy entrypoint script
COPY ./entrypoint.sh ./entrypoint.sh
RUN chmod +x ./entrypoint.sh

# Expose port
EXPOSE 4445

# Run the application with entrypoint script
CMD ["./entrypoint.sh"]
