FROM nginx:1.27-alpine-slim

# Build identifier injected at image build time by CI.
ARG BUILD_SHA=dev
ENV BUILD_SHA=${BUILD_SHA}

# Replace the default site and config with the project's own files.
RUN rm -f /etc/nginx/conf.d/default.conf \
    && rm -rf /usr/share/nginx/html/*
COPY nginx.conf /etc/nginx/nginx.conf
COPY index.html /usr/share/nginx/html/index.html

# Surface BUILD_SHA in the served page and as a small text file.
RUN sed -i "s/__BUILD_SHA__/${BUILD_SHA}/g" /usr/share/nginx/html/index.html \
    && printf '%s\n' "${BUILD_SHA}" > /usr/share/nginx/html/build.txt \
    && chown -R nginx:nginx /usr/share/nginx/html /etc/nginx \
    && chmod -R a+rX /usr/share/nginx/html

EXPOSE 8080

# Run as the unprivileged nginx user shipped in the base image.
USER nginx

HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
    CMD wget -q -O /dev/null http://127.0.0.1:8080/healthz || exit 1

CMD ["nginx", "-g", "daemon off;"]
