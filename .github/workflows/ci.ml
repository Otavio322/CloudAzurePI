name: ci

on:
  push:
  pull_request:

jobs:
  backend:
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: Backend
    env:
      NODE_ENV: test
      DB_USER: teste
      DB_PASSWORD: teste
      JWT_SECRET: segredo-de-teste-apenas-para-ci-0123456789
      ENCRYPTION_KEY: 0000000000000000000000000000000000000000000000000000000000000000
    steps:
      - uses: actions/checkout@v4

      - uses: actions/setup-node@v4
        with:
          node-version: 22
          cache: npm
          cache-dependency-path: Backend/package-lock.json

      - run: npm ci
      - run: npm run build --if-present
      - run: npm test

  frontend:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Conferir estrutura do front
        run: |
          test -f Frontend/index.html
          test -f Frontend/shared/js/auth.js