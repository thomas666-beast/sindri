import { defineConfig, loadEnv } from 'vite';
import vue from '@vitejs/plugin-vue';

export default defineConfig(({ mode }) => {
  // Load VITE_* from .env / .env.local / .env.[mode]. Shell env wins.
  const env = loadEnv(mode, process.cwd(), 'VITE_');
  const apiTarget = env.VITE_API_URL ?? 'http://localhost:8080';

  return {
    plugins: [vue()],
    // vue-i18n: composition API only, no legacy/devtools code in the bundle.
    define: {
      __VUE_I18N_FULL_INSTALL__: false,
      __VUE_I18N_LEGACY_API__: false,
      __INTLIFY_PROD_DEVTOOLS__: false,
      __VUE_PROD_DEVTOOLS__: false,
      __VUE_OPTIONS_API__: true,
    },
    build: {
      target: 'es2020',
      cssCodeSplit: true,
      chunkSizeWarningLimit: 600,
      rollupOptions: {
        output: {
          // Long-cacheable vendor chunks: app deploys don't bust them.
          manualChunks(id: string) {
            if (!id.includes('node_modules')) return;
            if (id.includes('vue-i18n') || id.includes('@intlify')) return 'i18n';
            if (id.includes('axios')) return 'axios';
            if (id.includes('vue') || id.includes('pinia')) return 'vue';
          },
        },
      },
    },
    server: {
      port: 5173,
      proxy: {
        '/api': {
          target: apiTarget,
          changeOrigin: true,
          ws: true,
        },
        '/uploads': {
          target: apiTarget,
          changeOrigin: true,
        },
      },
    },
  };
});
