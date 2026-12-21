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
const portrait = matchMedia('(max-width:760px) and (orientation:portrait)')
const stage = $('.stage')
const tour = $('#tour')
const film = $('.film')
const review = $('.review')
const together = $('.together')
const clock = $('.clock')
const timer = $('.english strong')
const cinema = $('.cinema video')
const saved = $('.first video')
const replay = $('.middle video')
const friends = $('.pair video')
if (ja) {
  document.querySelectorAll('[data-screen]').forEach(image => image.src = image.dataset.screen)
}

const clamp = value => Math.max(0, Math.min(1, value))
function ease(value, start, end) {
  const x = clamp((value - start) / (end - start))
  return x * x * (3 - 2 * x)
}
function formatTime(seconds) {
  return [Math.floor(seconds / 60), seconds % 60].map(n => String(n).padStart(2,'0')).join(':')
}

// Coalesce seeks while the browser decodes a frame, especially on mobile Safari.
function seek(video, seconds) {
  if (video.dataset.clip && !video.hasAttribute('src')) {
    video.preload = 'auto'
    video.src = video.dataset.clip
  }
  if (video.readyState < 2 || video.seeking) return
  const target = Math.min(seconds, video.duration - .05)
  if (Math.abs(video.currentTime - target) > .025) video.currentTime = target
}
for (const video of document.querySelectorAll('main video')) {
  video.addEventListener('loadedmetadata', schedule)
  video.addEventListener('loadeddata', schedule)
  video.addEventListener('seeked', schedule)
}
function renderTour(progress) {
  const t = reduced.matches ? Math.round(progress) : progress
  const fold = ease(t,0,.85)
  const cross = ease(t,1.03,1.94)
  const index = t < .5 ? 0 : t < 1.5 ? 1 : 2
  const style = stage.style
  style.setProperty('--fold',fold)
  style.setProperty('--p',t/2)
  style.setProperty('--sides',1-fold)
  style.setProperty('--travel',-96*cross+'%')
  style.setProperty('--yaw',reduced.matches ? '0deg' : (-9*(1-fold)+25*Math.sin(cross*Math.PI))+'deg')
  style.setProperty('--roll',reduced.matches ? '0deg' : (4*(1-fold)-4*cross)+'deg')
  style.setProperty('--size',1+fold*.08+Math.sin(cross*Math.PI)*(portrait.matches ? .05 : .23))
  style.setProperty('--blue-in',ease(t,1.18,1.8))
  $('.scroll').inert = index !== 0
  scenes.forEach((scene,i)=>{
    scene.inert = index !== i
    if (scene.inert) return
    const distance = t-i
    const fadeStart = i === 1 && distance > 0 ? .08 : .21
    scene.style.opacity = 1-ease(Math.abs(distance),fadeStart,.5)
    scene.style.translate = '0 '+(-distance*14)+'svh'
  })
  timer.textContent = formatTime(Math.round(1137+363*fold))
  seek(intro,ja ? 1.35+5.9*t/2 : 3.36*t/2)
}
function renderFilm(t) {
  const elapsed = ease(t,0,.76)
  const fade = ease(t,.63,.84)
  film.style.setProperty('--elapsed',elapsed)
  film.style.setProperty('--curve', (1-ease(t,0,.38))*5+'vw')
  film.style.setProperty('--zoom', reduced.matches ? 1 : .84+.16*ease(t,0,.38)+.14*fade)
  clock.style.opacity = 1-fade
  clock.style.transform = 'scale('+(1+fade*.45)+')'
  clock.firstElementChild.textContent = formatTime(Math.round(elapsed*1500))
  $('.cinema h2').style.opacity = fade
  $('.cinema h2').style.translate = '0 '+(1-fade)*8+'svh'
  seek(cinema,3.36*t)
}
function renderGallery(t) {
  const spread = reduced.matches ? 1 : ease(t,0,.57)
  review.style.setProperty('--spread',spread)
  $('.devices').style.transform = 'scale('+(1.22-.22*spread)+')'
  seek(saved,1.4*ease(t,0,.5))
  seek(replay,1.15*ease(t,.3,.86))
}
let queued = false
function update() {
  queued = false
  const height = stage.offsetHeight
  const top = tour.getBoundingClientRect().top
  const filmTop = film.getBoundingClientRect().top
  const reviewTop = review.getBoundingClientRect().top
  const friendsTop = together.getBoundingClientRect().top
  const inRange = (y,section) => y < height*1.4 && y > -section.offsetHeight
  if (inRange(top,tour)) renderTour(2*clamp(-top/(tour.offsetHeight-height)))
  if (inRange(filmTop,film)) {
    const t = clamp(-filmTop/(film.offsetHeight-height))
    renderFilm(reduced.matches ? Math.round(t) : t)
  }
  if (!ja) return
  if (inRange(reviewTop,review)) {
    const t = clamp(-reviewTop/(review.offsetHeight-height))
    renderGallery(reduced.matches ? Math.round(t) : t)
  }
  if (inRange(friendsTop,together)) {
    const t = reduced.matches ? 1 : ease(height-friendsTop,0,height)
    together.querySelector('.pair').style.transform = 'translateY('+(1-t)*18+'%)'
    seek(friends,1.95*t)
  }
}
function schedule() {
  if (!queued) requestAnimationFrame(update)
  queued = true
}
addEventListener('scroll',schedule,{passive:true})
addEventListener('resize',schedule)
reduced.addEventListener('change',schedule)
update()
