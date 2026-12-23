import { App } from './app.ts'
import { demoHost } from './demo-host.ts'
import { tauriHost } from './tauri-host.ts'

new App('__TAURI_INTERNALS__' in window ? tauriHost() : demoHost())
