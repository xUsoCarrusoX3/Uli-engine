FROM node:20-alpine
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev
COPY server.js accountStore.js competitive.js competitiveStore.js compatRoutes.js baseCharts.json ./
EXPOSE 2567
CMD ["node", "server.js"]
