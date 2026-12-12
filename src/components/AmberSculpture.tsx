"use client";

import { useEffect, useRef } from "react";

// Project cross-sections of a twisted torus. Redraw only when its box changes.
export default function AmberSculpture() {
  const ref = useRef<HTMLCanvasElement>(null);
  useEffect(() => {
    const canvas = ref.current;
    const ctx = canvas?.getContext("2d");
    if (!canvas || !ctx) return;
    function draw() {
      if (!canvas || !ctx) return;
      const size = Math.round(
        canvas.clientWidth * Math.min(devicePixelRatio, 2),
      );
      if (!size) return;
      canvas.width = size;
      canvas.height = size;
      ctx.setTransform(size / 600, 0, 0, size / 600, size / 2, size / 2);
      ctx.rotate(-0.54);
      ctx.globalCompositeOperation = "lighter";
      const tau = Math.PI * 2;
      for (let ring = 0; ring < 186; ring++) {
        const u = (ring / 186) * tau;
        const light = (1 + Math.cos(u - 0.8)) / 2;
        ctx.strokeStyle = `rgba(255,${125 + light * 65},${35 + light * 74},${0.28 + light * 0.58})`;
        ctx.lineWidth = 0.9;
        ctx.beginPath();
        for (let point = 0; point <= 96; point++) {
          const v = (point / 96) * tau;
          const twist = v + u * 2;
          const radius = 172 + 65 * Math.cos(twist) + 16 * Math.cos(3 * u);
          const x = radius * Math.cos(u + 0.24 * Math.sin(v));
          const y =
            radius * Math.sin(u + 0.24 * Math.sin(v)) * 0.73 +
            79 * Math.sin(twist) +
            29 * Math.sin(2 * u);
          if (point === 0) ctx.moveTo(x, y);
          else ctx.lineTo(x, y);
        }
        ctx.stroke();
      }
    }
    const observer = new ResizeObserver(draw);
    observer.observe(canvas);
    draw();
    return () => observer.disconnect();
  }, []);
  return <canvas className="amber-sculpture" ref={ref} />;
}
