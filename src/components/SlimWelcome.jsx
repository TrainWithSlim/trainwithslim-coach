import { Link } from "react-router-dom";

const demos = [
  ["Goblet", "Goblet squat", "Keep the weight close to your chest."],
  ["Preacher", "Preacher curl", "Control the weight on the way down."],
];

export default function SlimWelcome() {
  return <main className="mx-auto max-w-4xl px-4 py-6 md:py-12">
    <section className="relative isolate overflow-hidden rounded-3xl bg-neutral-950 text-white">
      <img src="/slim/slim.webp" alt="Coach Slim in his TrainWithSlim hoodie" className="absolute right-0 top-0 h-72 w-full object-cover object-[center_26%] md:h-full md:w-1/2" />
      <div className="absolute inset-0 bg-gradient-to-t from-neutral-950 from-45% via-transparent md:bg-gradient-to-r md:from-50% md:to-transparent" />
      <div className="relative px-5 pb-6 pt-48 md:w-3/5 md:p-10">
        <p className="text-sm font-bold uppercase tracking-widest"><span className="mr-2 text-red-400">●</span>TrainWithSlim</p>
        <h1 className="display mt-3 text-3xl leading-none md:text-5xl">Get stronger.<br/>Start where you are.</h1>
        <p className="mt-4 max-w-sm text-sm leading-relaxed text-neutral-200">I’m Slim, a strength coach in Baton Rouge. Whether it’s your first day in the gym or your first day back, I’ll help you learn the lifts and build a routine you can stick with.</p>
        <Link to="/login" className="mt-6 block rounded-xl bg-white p-3 text-center font-bold text-black">Sign in to coaching →</Link>
        <p className="mt-2 text-center text-xs text-neutral-300">Use the one-time code sent to your email.</p>
      </div>
    </section>
    <section className="mt-8">
      <h2 className="display text-2xl">Form tips with Slim</h2>
      <div className="mt-4 grid grid-cols-2 gap-3 md:gap-6">
        {demos.map(([file,title,cue])=><article key={file}>
          <video className="aspect-[9/16] w-full rounded-2xl bg-black" controls muted playsInline preload="none" aria-label={title + " demonstration"} poster={'/slim/'+file+'.webp'} src={'/slim/'+file+'.mp4'} />
          <h3 className="mt-3 font-bold">{title}</h3><p className="mt-1 text-sm opacity-80">{cue}</p>
        </article>)}
      </div>
      <a className="mt-6 block rounded-xl bg-red-700 p-4 text-center font-bold text-white" href="https://www.youtube.com/@TrainWithSlim" target="_blank" rel="noopener noreferrer">Watch TrainWithSlim on YouTube ↗</a>
    </section>
  </main>;
}
