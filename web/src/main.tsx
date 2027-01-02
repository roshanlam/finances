import { StrictMode } from "react"
import { createRoot } from "react-dom/client"
import { BrowserRouter } from "react-router-dom"

import App from "./App"
import "./index.css"
import { ON_RELAY, awaySecret, openAway } from "./lib/away"
import { DEMO, installDemo } from "./lib/demo"

const root = createRoot(document.getElementById("root")!)

function start() {
  root.render(
    <StrictMode>
      <BrowserRouter>
        <App />
      </BrowserRouter>
    </StrictMode>,
  )
}

/** The away view has nothing to show without its copy: say why, plainly. */
function refuse(why: string) {
  root.render(
    <main className="mx-auto max-w-sm p-8 text-sm">
      <p className="text-base font-medium">finances</p>
      <p className="mt-2 text-[var(--color-ink-secondary)]">{why}</p>
    </main>,
  )
}

const secret = awaySecret()
if (secret) {
  openAway(secret).then(start, (e: Error) => refuse(e.message))
} else if (ON_RELAY) {
  refuse(
    "This page shows your own numbers on your phone. Open it with the code on your computer: the phone button in finances, then Away from home.",
  )
} else {
  if (DEMO) installDemo()
  start()
}
