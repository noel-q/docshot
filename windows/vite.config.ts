import { defineConfig } from 'vite'

export default defineConfig({
  clearScreen: false,
  server: { port: 1420, strictPort: true },
  build: { target: 'chrome120', rollupOptions: { input: ['overlay.html', 'cards.html', 'pin.html', 'settings.html'] } },
})
