FROM node:22-alpine
WORKDIR /app
COPY central_neon/package.json ./package.json
RUN npm install --omit=dev --ignore-scripts --no-audit --no-fund
COPY central_neon/ ./central_neon/
COPY fly_sst_qa/server.mjs ./server.mjs
COPY fly_sst_qa/access.mjs ./access.mjs
COPY fly_sst_qa/server.test.mjs ./server.test.mjs
COPY fly_sst_qa/native-bridge*.mjs ./fly_sst_qa/
RUN node --test server.test.mjs fly_sst_qa/native-bridge.test.mjs central_neon/external-report-pdf-extract.test.mjs
ENV NODE_ENV=production PORT=8080 SST_ENVIRONMENT=homologacao SST_NATIVE_ENABLED=false SST_FLY_QA_DB_PREFLIGHT=false
USER node
EXPOSE 8080
CMD ["node","server.mjs"]
