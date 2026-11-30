import { readFileSync } from 'node:fs'
import { defineConfig, type Plugin } from 'vite'
import react from '@vitejs/plugin-react'

const localWebAppUrl = 'http://127.0.0.1:3100'
const { version } = JSON.parse(readFileSync(new URL('./package.json', import.meta.url), 'utf8')) as { version: string }
const icons = { 16: 'icons/icon-16.png', 32: 'icons/icon-32.png', 48: 'icons/icon-48.png', 128: 'icons/icon-128.png' }

function manifestPlugin(isProduction: boolean): Plugin {
  return {
    name: 'rolesave-manifest',
    generateBundle() {
      const manifest = {
        manifest_version: 3,
        name: 'RoleSave Application Tracker',
        description: 'Save job descriptions to your own RoleSave server.',
        version,
        minimum_chrome_version: '116',
        icons,
        background: { service_worker: 'background.js', type: 'module' },
        permissions: ['activeTab', 'pageCapture', 'scripting', 'storage'],
        // Each person runs their own server, so the extension asks for access
        // to that one address when they connect it, and to nothing else.
        // Development builds can already reach the local stack on any port.
        host_permissions: isProduction ? [] : ['http://127.0.0.1/*', 'http://localhost/*'],
        optional_host_permissions: ['https://*/*', 'http://*/*'],
        action: { default_icon: icons, default_title: 'Save job to RoleSave', default_popup: 'index.html' },
      }
      this.emitFile({ type: 'asset', fileName: 'manifest.json', source: JSON.stringify(manifest, null, 2) })
    },
  }
}

export default defineConfig(({ mode }) => {
  const isProduction = mode === 'production'
  // A development build suggests the local dashboard on the connect screen, or
  // the one NEXT_PUBLIC_SITE_URL names in the build command. A release suggests
  // nothing, and works with any RoleSave server.
  const suggestedServer = isProduction ? '' : process.env.NEXT_PUBLIC_SITE_URL || localWebAppUrl

  return {
    plugins: [react(), manifestPlugin(isProduction)],
    build: {
      rollupOptions: {
        input: { popup: 'index.html', background: 'src/background.ts' },
        // The manifest names the background script, so its file name must not change.
        output: { entryFileNames: (chunk) => (chunk.name === 'background' ? 'background.js' : 'assets/[name]-[hash].js') },
      },
    },
    define: {
      'import.meta.env.VITE_DEFAULT_SERVER_URL': JSON.stringify(suggestedServer),
    },
  }
})
