"use client";
// shigusa: React 接続層
import { useEffect, useRef, useState, useSyncExternalStore, type DependencyList, type HTMLAttributes, type ReactNode, type Ref } from "react";
import { engine, type Model, type ModelState, type Vec3 } from "./core.ts";
import { createStage, type Stage } from "./three.ts";

/** モデルを1つだけ作り、部品が消えるまで使い続ける。deps を渡すと、その値が変わったときに作り直す(色を変えたいときなど)。 */
export function useModel<M extends Model>(create: () => M, deps: DependencyList = []): M {
  const [kept] = useState(() => ({ model: create(), deps }));
  if (deps.length !== kept.deps.length || deps.some((d, i) => !Object.is(d, kept.deps[i]))) {
    kept.model = create();
    kept.deps = deps;
  }
  return kept.model;
}

export type ModelViewProps = {
  model: Model;
  /** カメラの位置。 */ eye?: Vec3;
  /** カメラが見る点。 */ lookAt?: Vec3;
  /** 高さ0に、影を受ける見えない床を置く。 */ floor?: boolean;
  /** 暗い画面でも輪郭が見える光にする。 */ dark?: boolean;
  /** 3D を表示できない端末で、代わりに出すもの。 */ fallback?: ReactNode;
  ref?: Ref<HTMLDivElement>;
} & Omit<HTMLAttributes<HTMLDivElement>, "children">;

/**
 * モデルを表示する。動いている間は3Dの絵だけを描き直し、React の再描画は起きない。
 * 大きさは style や className で決める。aria-label を書くと画像として読み上げられ、書かなければ飾りとして読み飛ばされる。
 */
export function ModelView({ model, eye = [1.6, 1.8, 4.4], lookAt = [0, 1, 0], floor = true, dark = false, fallback = null, ref, ...rest }: ModelViewProps) {
  const box = useRef<HTMLDivElement>(null), stage = useRef<Stage | null>(null);
  const [failed, setFailed] = useState(false);
  useEffect(() => {
    const div = box.current!, canvas = document.createElement("canvas");
    canvas.style.cssText = "display:block;width:100%;height:100%";
    let s: Stage;
    try { s = createStage(canvas, model, floor, dark); } catch (error) {
      console.warn("shigusa: この端末では3Dを表示できないため、fallback を表示します。", error);
      setFailed(true);
      return;
    }
    setFailed(false);
    stage.current = s;
    div.append(canvas);
    const size = new ResizeObserver(() => s.resize(div.clientWidth, div.clientHeight));
    size.observe(div);
    const seen = new IntersectionObserver((entries) => s.visible(entries.at(-1)!.isIntersecting));
    seen.observe(div);
    return () => { seen.disconnect(); size.disconnect(); s.dispose(); canvas.remove(); stage.current = null; };
  }, [model, floor, dark]);
  useEffect(() => model.show(), [model]);
  useEffect(() => { stage.current?.look(eye, lookAt); }, [model, floor, dark, ...eye, ...lookAt]);
  useEffect(() => {
    const q = window.matchMedia("(prefers-reduced-motion: reduce)");
    const sync = () => { engine.reducedMotion = q.matches; };
    sync();
    q.addEventListener("change", sync);
    return () => q.removeEventListener("change", sync);
  }, []);
  // 利用者の ref にも同じ要素を渡す
  useEffect(() => {
    if (!ref) return;
    if (typeof ref !== "function") { ref.current = box.current; return () => { ref.current = null; }; }
    const done = ref(box.current);
    return typeof done === "function" ? done : () => { ref(null); };
  }, [ref]);
  const named = rest["aria-label"] || rest["aria-labelledby"];
  return <div ref={box} {...(named ? { role: "img" } : { "aria-hidden": true })} {...rest}>{failed ? fallback : null}</div>;
}

/** 状態を読む。変わったときだけ再描画される。 */
export function useModelState<T>(state: ModelState<T>): T {
  const get = () => state.value;
  return useSyncExternalStore(state.subscribe, get, get);
}
