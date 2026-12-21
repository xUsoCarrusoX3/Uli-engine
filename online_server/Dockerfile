FROM node:20-alpine
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev
COPY server.js accountStore.js ./
EXPOSE 2567
CMD ["node", "server.js"]
