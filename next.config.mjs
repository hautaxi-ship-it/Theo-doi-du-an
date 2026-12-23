/** @type {import('next').NextConfig} */
const nextConfig = {
  reactStrictMode: false,
  // NEXT_DIST_DIR=.next-kiem-tra → build vào thư mục riêng, không đụng .next của `npm run dev` đang chạy
  distDir: process.env.NEXT_DIST_DIR || '.next',
};

export default nextConfig;
