import { readFileSync } from 'node:fs'
import { registerHooks } from 'node:module'

// DevEco bundles Node 24. Run the actual ArkTS models in memory using
// native type stripping. Only replace platform modules supplied by a test.
export function loadModels(stubs = {}) {
  const base = new URL('../entry/src/main/ets/model/', import.meta.url)
  registerHooks({
    resolve(name, context, next) {
      if (context.parentURL?.startsWith(base.href)) {
        if (Object.hasOwn(stubs, name)) {
          return { url: 'data:text/javascript,' + encodeURIComponent(stubs[name]), shortCircuit: true }
        }
        if (name.startsWith('./')) {
          return { url: new URL(name + '.ets', base).href, shortCircuit: true }
        }
      }
      return next(name, context)
    },
    load(url, context, next) {
      if (!url.startsWith(base.href)) return next(url, context)
      return { format: 'module-typescript', source: readFileSync(new URL(url), 'utf8'), shortCircuit: true }
    }
  })
  return name => import(new URL(name + '.ets', base).href)
}
