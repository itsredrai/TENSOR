import tailwindcss from '@tailwindcss/vite'
import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

export default defineConfig({
  plugins: [react(), tailwindcss()],
  clearScreen: false,
  // Fonts inlined as data: URLs would miss the window's content security policy on some builds.
  build: { target: 'chrome120', assetsInlineLimit: 0, chunkSizeWarningLimit: 900 },
})
