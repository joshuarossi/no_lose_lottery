import { BrowserRouter, Routes, Route } from 'react-router-dom';
import { Providers } from './providers';
import Home from './pages/Home';
import Account from './pages/Account';
import History from './pages/History';

export default function App() {
  return (
    <Providers>
      <BrowserRouter>
        <Routes>
          <Route path="/" element={<Home />} />
          <Route path="/account" element={<Account />} />
          <Route path="/history" element={<History />} />
        </Routes>
      </BrowserRouter>
    </Providers>
  );
}
