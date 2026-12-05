// This marker never travels to WordPress. The originating Frontman session and
// the WordPress administrator's separate proof are both required on resume.
const storageKey = "frontman:wordpress-launch"
const launch = document.querySelector<HTMLAnchorElement>("#wordpress-launch")
const resume = document.querySelector<HTMLFormElement>("#wordpress-resume, #wordpress-returned")

if (launch?.dataset.marker) {
  try {
    sessionStorage.setItem(storageKey, launch.dataset.marker)
    location.replace(launch.href)
  } catch {
    // The ordinary editor connection remains available if storage is disabled.
    launch.insertAdjacentText("beforebegin", "Tab storage is unavailable. Use Open Frontman in WordPress to connect instead. ")
  }
} else if (resume) {
  let marker: string | null = null
  try {
    marker = sessionStorage.getItem(storageKey)
  } catch {
    // Leave the server-rendered recovery instructions visible.
  }
  if (marker) {
    (resume.elements.namedItem("marker") as HTMLInputElement).value = marker
    document.getElementById("wordpress-resume-recovery")!.hidden = true
    resume.requestSubmit()
  }
}
