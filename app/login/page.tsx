import { Suspense } from 'react';
import { LoginForm } from '@/components/login-form';
export default function Login(){return <Suspense fallback={<p>Loading…</p>}><LoginForm/></Suspense>}
