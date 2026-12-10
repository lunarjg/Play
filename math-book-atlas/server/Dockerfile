FROM node:24-bookworm-slim
WORKDIR /opt/math-atlas
COPY --chown=node:node site/ ./site/
COPY --chown=node:node server/index.mjs server/storage.mjs ./server/
RUN mkdir -p /var/lib/math-atlas && chown node:node /var/lib/math-atlas
ENV NODE_ENV=production HOST=0.0.0.0 PORT=3000 ATLAS_DB=/var/lib/math-atlas/accounts.sqlite
USER node
EXPOSE 3000
CMD ["node", "server/index.mjs"]
