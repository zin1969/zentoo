import type { Metadata } from "next";
import { Geist, Geist_Mono } from "next/font/google";
import JapaneseValidation from "./components/JapaneseValidation";
import "./globals.css";

const geistSans = Geist({
  variable: "--font-geist-sans",
  subsets: ["latin"],
});

const geistMono = Geist_Mono({
  variable: "--font-geist-mono",
  subsets: ["latin"],
});

export const metadata: Metadata = {
  title: "Zentoo",
  description: "お小遣い帳",
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="ja">
      <body
        className={`${geistSans.variable} ${geistMono.variable} antialiased`}
      >
        <JapaneseValidation />
        {children}
      </body>
    </html>
  );
}
