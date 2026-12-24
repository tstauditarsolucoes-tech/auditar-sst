FROM node:22-alpine
WORKDIR /app
COPY central_neon/package.json ./package.json
RUN npm install --omit=dev --ignore-scripts --no-audit --no-fund
COPY central_neon/ ./central_neon/
COPY fly_sst_prod/ ./fly_sst_prod/
RUN node central_neon/build-original-portal-qa.mjs fly_sst_prod/original-client-portal.html --production-preview > fly_sst_prod/client-portal.html
RUN node central_neon/build-original-portal-qa.mjs fly_sst_prod/original-client-portal.html --production-preview --admin-preview > fly_sst_prod/client-admin-portal.html
RUN node --test fly_sst_prod/deployment-target.test.mjs fly_sst_prod/technician-web-page.test.mjs fly_sst_prod/first-access-runtime.test.mjs fly_sst_prod/first-access-qa-runtime.test.mjs fly_sst_prod/admin-panel-runtime.test.mjs fly_sst_prod/original-portal-page.test.mjs fly_sst_prod/server.test.mjs fly_sst_prod/identity-runtime.test.mjs fly_sst_prod/stage-http.test.mjs fly_sst_prod/client-panel-runtime.test.mjs fly_sst_prod/client-panel-media-runtime.test.mjs central_neon/portal-original-qa.test.mjs fly_sst_prod/r2-production.test.mjs central_neon/cloudflare-r2-media-v1.test.mjs central_neon/native-preflight.test.mjs central_neon/native-hosting.test.mjs
ENV NODE_ENV=production PORT=8080
USER node
EXPOSE 8080
CMD ["node","fly_sst_prod/server.mjs"]

