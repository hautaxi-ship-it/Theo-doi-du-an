import type { Config } from "tailwindcss";

const config: Config = {
  darkMode: ["class"],
  content: [
    "./src/pages/**/*.{js,ts,jsx,tsx,mdx}",
    "./src/components/**/*.{js,ts,jsx,tsx,mdx}",
    "./src/app/**/*.{js,ts,jsx,tsx,mdx}",
  ],
  theme: {
    extend: {
      // Màu theo giao diện (Xanh nhạt / Sáng / Tối): mọi giá trị là biến CSS khai báo một chỗ trong src/app/globals.css.
      // blue = màu nhấn (nút chính, liên kết, thanh tiến độ); slate = màu trung tính (chữ, viền, nền phụ).
      colors: {
        background: "var(--background)",
        foreground: "var(--foreground)",
        blue: { 50: "rgb(var(--acc-50) / <alpha-value>)", 100: "rgb(var(--acc-100) / <alpha-value>)", 200: "rgb(var(--acc-200) / <alpha-value>)", 300: "rgb(var(--acc-300) / <alpha-value>)", 400: "rgb(var(--acc-400) / <alpha-value>)", 500: "rgb(var(--acc-500) / <alpha-value>)", 600: "rgb(var(--acc-600) / <alpha-value>)", 700: "rgb(var(--acc-700) / <alpha-value>)", 800: "rgb(var(--acc-800) / <alpha-value>)", 900: "rgb(var(--acc-900) / <alpha-value>)", 950: "rgb(var(--acc-950) / <alpha-value>)" },
        slate: { 50: "rgb(var(--neu-50) / <alpha-value>)", 100: "rgb(var(--neu-100) / <alpha-value>)", 200: "rgb(var(--neu-200) / <alpha-value>)", 300: "rgb(var(--neu-300) / <alpha-value>)", 400: "rgb(var(--neu-400) / <alpha-value>)", 500: "rgb(var(--neu-500) / <alpha-value>)", 600: "rgb(var(--neu-600) / <alpha-value>)", 700: "rgb(var(--neu-700) / <alpha-value>)", 800: "rgb(var(--neu-800) / <alpha-value>)", 900: "rgb(var(--neu-900) / <alpha-value>)", 950: "rgb(var(--neu-950) / <alpha-value>)" },
        page: "var(--page-bg)",
        surface: "var(--surface)",
        line: "var(--line)",
        sb: {
          DEFAULT: "var(--sb-bg)",
          fg: "var(--sb-fg)",
          muted: "var(--sb-muted)",
          hover: "var(--sb-hover)",
          open: "var(--sb-open)",
          active: "var(--sb-active)",
          "active-fg": "var(--sb-active-fg)",
          line: "var(--sb-line)",
          card: "var(--sb-card)",
          mark: "var(--sb-mark)",
        },
        brand: {
          DEFAULT: "var(--brand)",
          accent: "var(--brand-accent)",
          sub: "var(--brand-sub)",
        },
        // Màu riêng 3 nhà máy: chữ đậm (đọc rõ) và màu nhạt (viền, nền)
        plant: {
          thck: "var(--plant-thck)",
          "thck-soft": "var(--plant-thck-soft)",
          tbcd: "var(--plant-tbcd)",
          "tbcd-soft": "var(--plant-tbcd-soft)",
          nmk: "var(--plant-nmk)",
          "nmk-soft": "var(--plant-nmk-soft)",
        },
        thaco: {
          blue: "#0A3D78",
          red: "#C8102E",
          gray: "#F4F6F9",
          dark: "#1A202C",
        },
      },
      borderRadius: {
        lg: "var(--radius)",
        md: "calc(var(--radius) - 2px)",
        sm: "calc(var(--radius) - 4px)",
      },
    },
  },
  plugins: [],
};
export default config;
