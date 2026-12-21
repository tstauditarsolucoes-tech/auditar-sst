# Auditar SST — servidor no Fly.io. Sem segredos na imagem: use `fly secrets set`.
FROM node:22-bookworm-slim
WORKDIR /app
COPY central_neon/package.json central_neon/package-lock.json ./central_neon/
RUN cd central_neon && npm ci --omit=dev --ignore-scripts && npm cache clean --force \
 && useradd --create-home --uid 10001 app
COPY central_neon/ ./central_neon/
COPY deploy/fly/site/ ./site/
COPY deploy/fly/download/ ./download/
# Pacotes só entram se baterem com o SHA256SUMS aprovado; o servidor confere de novo ao iniciar.
RUN for d in site download; do \
      if [ -f "$d/SHA256SUMS" ]; then (cd "$d" && sha256sum --check --strict --quiet SHA256SUMS) || exit 1; fi; \
    done
ENV NODE_ENV=production
USER app
EXPOSE 8080
CMD ["node","central_neon/start-fly.mjs"]
