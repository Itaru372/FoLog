const $ = selector => document.querySelector(selector)
const ja = document.documentElement.lang === 'ja'
if (ja) {
  document.title = 'FoLog｜勉強タイマーとタイムラプス'
  $('meta[name=description]').content = '勉強した時間を動画に。iPhoneで勉強時間と手元のタイムラプスを記録できます。'
  $('.lang').href = '?en'
  $('.lang').lang = 'en'
  $('.lang').textContent = 'English'
  $('.close').ariaLabel = '閉じる'
}
document.querySelectorAll('[data-ja]').forEach(el => {
  el.innerHTML = (ja ? el.dataset.ja : el.textContent).replace('|','<br>')
})
const intro = $('#intro')
const movie = $('dialog video')
if (!ja) intro.poster = 'desk.jpg'
movie.src = intro.src = ja ? 'intro.mp4' : 'desk.mp4'
movie.preload = 'none'
const dialog = $('dialog')
$('.play').onclick = () => {
  dialog.showModal()
  movie.currentTime = 0
  movie.play().catch(()=>{})
}
$('.close').onclick = () => dialog.close()
dialog.onclick = event => { if(event.target === dialog) dialog.close() }
dialog.onclose = () => movie.pause()
const scenes = [...document.querySelectorAll('article')]
const reduced = matchMedia('(prefers-reduced-motion: reduce)')
const clamp = x => Math.max(0, Math.min(1,x))
const stage = $('.stage')
let current, frame, queued
function update() {
  queued = false
  const position = 3 * clamp(scrollY / ($('#tour').offsetHeight - stage.offsetHeight))
  const index = Math.min(3, Math.floor(position + .48))
  if (current !== index) {
    current = index
    scenes.forEach((el,i)=>el.inert = i !== index)
    $('.scroll').inert = index !== 0
  }
  const t = reduced.matches ? index : position
  const fold = clamp(t*1.5)
  stage.style.setProperty('--fold',fold)
  stage.style.setProperty('--end',clamp((t-2.42)*2.4))
  stage.style.setProperty('--p',t/3)
  const seconds = Math.round(1137+363*clamp(t))
  $('.english strong').textContent = Math.floor(seconds/60)+':'+String(seconds%60).padStart(2,'0')
  const time = ja ? 1.35+5.9*clamp(t/2) : 3.36*clamp(t/3)
  if (intro.readyState && frame !== time) {
    intro.currentTime = time
    frame = time
  }
}
function schedule(){
  if (!queued) requestAnimationFrame(update)
  queued = true
}
addEventListener('scroll',schedule,{passive:true})
addEventListener('resize',schedule)
intro.addEventListener('loadedmetadata',schedule)
reduced.addEventListener('change',schedule)
update()
