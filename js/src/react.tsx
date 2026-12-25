// shigusa: React 接続層
import { useEffect, useRef, useState, useSyncExternalStore, type HTMLAttributes } from "react";
import { engine, type Model, type ModelState, type Vec3 } from "./core.ts";
import { createStage, type Stage } from "./three.ts";

/** モデルを1つだけ作り、部品が消えるまで使い続ける。 */
export function useModel<M extends Model>(create: () => M): M {
  return useState(create)[0];
}

type Props = {
  model: Model;
  /** カメラの位置。 */ eye?: Vec3;
  /** カメラが見る点。 */ lookAt?: Vec3;
  /** 高さ0に、影を受ける見えない床を置く。 */ floor?: boolean;
  /** 暗い画面でも輪郭が見える光にする。 */ dark?: boolean;
} & HTMLAttributes<HTMLDivElement>;

/** モデルを表示する。動いている間は3Dの絵だけを描き直し、React の再描画は起きない。 */
export function ModelView({ model, eye = [1.6, 1.8, 4.4], lookAt = [0, 1, 0], floor = true, dark = false, ...rest }: Props) {
  const box = useRef<HTMLDivElement>(null), stage = useRef<Stage | null>(null);
  useEffect(() => {
    const div = box.current!, canvas = document.createElement("canvas");
    canvas.style.cssText = "display:block;width:100%;height:100%";
    div.append(canvas);
    const s = (stage.current = createStage(canvas, model, floor, dark));
    const size = new ResizeObserver(() => s.resize(div.clientWidth, div.clientHeight));
    size.observe(div);
    const shown = model.whenShown();
    return () => { shown?.stop(); size.disconnect(); s.dispose(); canvas.remove(); stage.current = null; };
  }, [model, floor, dark]);
  useEffect(() => { stage.current?.look(eye, lookAt); }, [model, floor, dark, ...eye, ...lookAt]);
  useEffect(() => {
    const q = window.matchMedia("(prefers-reduced-motion: reduce)");
    const sync = () => { engine.reducedMotion = q.matches; };
    sync();
    q.addEventListener("change", sync);
    return () => q.removeEventListener("change", sync);
  }, []);
  return <div ref={box} role="img" {...rest} />;
}

/** 状態を読む。変わったときだけ再描画される。 */
export function useModelState<T>(state: ModelState<T>): T {
  const get = () => state.value;
  return useSyncExternalStore(state.subscribe, get, get);
}
