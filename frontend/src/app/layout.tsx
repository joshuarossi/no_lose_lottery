import type { Metadata } from 'next';
import { Geist } from 'next/font/google';
import { Providers } from '@/providers';
import './globals.css';

const geist = Geist({ subsets: ['latin'] });

export const metadata: Metadata = {
  title: 'No-Loss Lottery',
  description: 'Prize-linked savings — deposit USDC, win weekly prizes, never lose principal.',
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body className={geist.className}>
        <Providers>{children}</Providers>
      </body>
    </html>
  );
}
