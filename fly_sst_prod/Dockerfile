FROM node:22-alpine
WORKDIR /app
COPY central_neon/package.json ./package.json
RUN npm install --omit=dev --ignore-scripts --no-audit --no-fund
COPY central_neon/ ./central_neon/
COPY fly_sst_prod/ ./fly_sst_prod/
COPY reference_sources/vercel-auditar-sst-dpl_3ZmYC3wMNGjcLDsnspAgyp94ksqa/ ./reference_sources/vercel-auditar-sst-dpl_3ZmYC3wMNGjcLDsnspAgyp94ksqa/
COPY feature_sources/panel-professional-v15.css ./feature_sources/panel-professional-v15.css
COPY tools/embed-original-ui-v1.mjs ./tools/embed-original-ui-v1.mjs
RUN node tools/embed-original-ui-v1.mjs
RUN node central_neon/build-original-portal-qa.mjs fly_sst_prod/original-client-portal.html --production-preview > fly_sst_prod/client-portal.html
RUN node central_neon/build-original-portal-qa.mjs fly_sst_prod/original-client-portal.html --production-preview --admin-preview > fly_sst_prod/client-admin-portal.html
RUN node --test fly_sst_prod/original-panel-runtime.test.mjs fly_sst_prod/original-panel-actions.test.mjs fly_sst_prod/deployment-target.test.mjs fly_sst_prod/technician-web-page.test.mjs fly_sst_prod/first-access-runtime.test.mjs fly_sst_prod/first-access-qa-runtime.test.mjs fly_sst_prod/first-access-invite-runtime.test.mjs fly_sst_prod/first-access-cipa-invite-runtime.test.mjs fly_sst_prod/cipa-staff-invites-runtime.test.mjs fly_sst_prod/cipa-member-runtime.test.mjs fly_sst_prod/admin-panel-runtime.test.mjs fly_sst_prod/original-portal-page.test.mjs fly_sst_prod/server.test.mjs fly_sst_prod/identity-runtime.test.mjs fly_sst_prod/stage-http.test.mjs fly_sst_prod/cipa-staff-runtime.test.mjs fly_sst_prod/technical-documents-runtime.test.mjs central_neon/cipa-staff-hosted-v1.test.mjs central_neon/cipa-staff-router.test.mjs fly_sst_prod/client-panel-runtime.test.mjs fly_sst_prod/client-panel-media-runtime.test.mjs central_neon/portal-original-qa.test.mjs fly_sst_prod/r2-production.test.mjs central_neon/cloudflare-r2-media-v1.test.mjs central_neon/native-preflight.test.mjs central_neon/native-hosting.test.mjs central_neon/original-ui-candidate-v1.test.mjs central_neon/legacy-read-router-v1.test.mjs central_neon/r2-primary-internal-v1.test.mjs central_neon/r2-published-report-backfill-v1.test.mjs fly_sst_prod/r2-primary-internal-runtime.test.mjs fly_sst_prod/r2-primary-readiness.test.mjs fly_sst_prod/publication-media-runtime.test.mjs fly_sst_prod/publication-pdf-replacement.test.mjs
ENV NODE_ENV=production PORT=8080
USER node
EXPOSE 8080
CMD ["node","fly_sst_prod/server.mjs"]


