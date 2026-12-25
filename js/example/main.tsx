// 種目はアプリのデータ。Flutter 版の例と同じ JSON をそのまま読む
import { useState } from "react";
import { createRoot } from "react-dom/client";
import { Mannequin, type Exercise } from "shigusa";
import { ModelView, useModel } from "shigusa/react";
import data from "../../shared/exercises.json";

const exercises = data as unknown as Record<string, Exercise>;
const labels: Record<string, string> = { squat: "スクワット", pushup: "腕立て伏せ", pullup: "懸垂", situp: "腹筋", lunge: "ランジ" };

function App() {
  const guide = useModel(() => new Mannequin({ build: "man", color: "#26272c", joint: "#ff7a1a" }));
  const [count, setCount] = useState(0);
  return (
    <main>
      <ModelView model={guide} dark style={{ width: 360, height: 480 }} aria-label="お手本のマネキン" />
      <div>{count === 0 ? "種目を選んでください" : `${count} 回目が終わりました`}</div>
      <div className="buttons">
        {Object.entries(exercises).map(([name, exercise]) => (
          <button key={name} onClick={() => { setCount(0); guide.play(exercise, { times: 3, onRep: setCount }); }}>{labels[name] ?? name}</button>
        ))}
        <button onClick={() => guide.greet()}>あいさつ</button>
      </div>
    </main>
  );
}

createRoot(document.getElementById("root")!).render(<App />);
