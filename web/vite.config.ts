import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// PEDLY_BASE is the path the site is served from: "/bikeinside/" on GitHub Pages
// (hannesassarsson.github.io/bikeinside), "/" on an own domain or locally.
export default defineConfig({
  base: process.env.PEDLY_BASE ?? '/',
  plugins: [react()],
})
