type AndroidAudioBridge = {
  publish: (message: string) => void
  notificationsEnabled: () => boolean
  shouldAskNotificationPermission: () => boolean
  requestNotifications: () => void
}

type AudioWindow = Window & {
  NativeAudioAndroid?: AndroidAudioBridge
  __nativeAudio?: { command: (name: string, source?: string) => void }
}

let activeAudio: HTMLAudioElement | null = null
let lastPositionUpdate = 0
const allowedCommands = new Set(['toggle', 'pause', 'back', 'forward'])

function androidBridge(): AndroidAudioBridge | undefined {
  return typeof window === 'undefined' ? undefined : (window as AudioWindow).NativeAudioAndroid
}

export function prepareAndroidAudioCard(): void {
  const bridge = androidBridge()
  if (!bridge || bridge.notificationsEnabled() || !bridge.shouldAskNotificationPermission()) return
  const english = document.documentElement.lang.toLowerCase().startsWith('en')
  const message = english
    ? 'Allow notifications so audio controls stay available when you leave Tebyan?'
    : 'تسمح بالإشعارات حتى تبقى أزرار الصوت متاحة عند مغادرة تبيان؟'
  if (window.confirm(message)) bridge.requestNotifications()
}

export function publishAndroidAudioCard(
  audio: HTMLAudioElement,
  op: 'state' | 'end' | 'close' = 'state',
  force = false,
): void {
  const bridge = androidBridge()
  if (!bridge) return
  const now = Date.now()
  if (op === 'state' && !force && now - lastPositionUpdate < 5_000 && activeAudio === audio) return
  lastPositionUpdate = now
  activeAudio = audio
  const english = document.documentElement.lang.toLowerCase().startsWith('en')
  try {
    bridge.publish(JSON.stringify({
      v: 1,
      op,
      source: 'article',
      id: 'quick-answer-audio',
      duration: Number.isFinite(audio.duration) ? audio.duration : 0,
      position: Number.isFinite(audio.currentTime) ? audio.currentTime : 0,
      playing: op === 'state' && !audio.paused && !audio.ended,
      supportsNext: false,
      english,
    }))
  } catch { /* Native controls never block playback. */ }
}

export function bindAndroidAudioCommands(audio: HTMLAudioElement): () => void {
  activeAudio = audio
  const audioWindow = window as AudioWindow
  if (!audioWindow.__nativeAudio) {
    audioWindow.__nativeAudio = {
      command(name) {
        if (!allowedCommands.has(name) || !activeAudio) return
        const current = activeAudio
        if (name === 'toggle') {
          if (current.paused) void current.play().catch(() => {})
          else current.pause()
        } else if (name === 'pause') current.pause()
        else if (name === 'back') current.currentTime = Math.max(0, current.currentTime - 15)
        else if (name === 'forward') current.currentTime = Math.min(
          Number.isFinite(current.duration) ? current.duration : current.currentTime + 15,
          current.currentTime + 15,
        )
      },
    }
  }
  return () => { if (activeAudio === audio) activeAudio = null }
}
