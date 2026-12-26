"use client";

import { useEffect } from "react";

type Control = HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement;

function isControl(target: EventTarget | null): target is Control {
  return (
    target instanceof HTMLInputElement || target instanceof HTMLSelectElement || target instanceof HTMLTextAreaElement
  );
}

function messageFor(control: Control) {
  const { validity } = control;

  if (validity.valueMissing) {
    if (control instanceof HTMLSelectElement) return "選んでください。";
    if (control instanceof HTMLInputElement && control.type === "checkbox") return "チェックを入れてください。";
    return "入力してください。";
  }
  if (control instanceof HTMLInputElement) {
    if (validity.badInput) return "数字を入力してください。";
    if (validity.rangeUnderflow) return `${control.min} 以上にしてください。`;
    if (validity.rangeOverflow) return `${control.max} 以下にしてください。`;
    if (validity.stepMismatch) return "入力できる刻みの数にしてください。";
  }
  if (!(control instanceof HTMLSelectElement)) {
    if (validity.tooShort) return `${control.minLength} 文字以上にしてください。`;
    if (validity.tooLong) return `${control.maxLength} 文字以内にしてください。`;
  }

  return "入力の形を確かめてください。";
}

// 入力もれなどのブラウザの吹き出しは、ブラウザの言語で出る。日本語の文に差し替える
export default function JapaneseValidation() {
  useEffect(() => {
    // ここで文を入れた欄。残すと送信できないままになるので、入力か次のクリック（送信を含む）で消す
    const replaced = new Set<Control>();
    const clear = (control: Control) => {
      if (replaced.delete(control)) control.setCustomValidity("");
    };

    const onInvalid = (event: Event) => {
      const control = event.target;
      if (!isControl(control)) return;

      clear(control);
      // 欄が自分で入れた文は、そのまま出す
      if (control.validity.customError || control.validity.valid) return;

      control.setCustomValidity(messageFor(control));
      replaced.add(control);
    };
    const onEdit = (event: Event) => {
      if (isControl(event.target)) clear(event.target);
    };
    // Enter での送信も、送信ボタンのクリックとして届く
    const onClick = () => [...replaced].forEach(clear);

    document.addEventListener("invalid", onInvalid, true);
    document.addEventListener("input", onEdit, true);
    document.addEventListener("change", onEdit, true);
    document.addEventListener("click", onClick, true);

    return () => {
      document.removeEventListener("invalid", onInvalid, true);
      document.removeEventListener("input", onEdit, true);
      document.removeEventListener("change", onEdit, true);
      document.removeEventListener("click", onClick, true);
      onClick();
    };
  }, []);

  return null;
}
