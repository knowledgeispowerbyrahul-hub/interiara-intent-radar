'use client';
import { useState, type FormEvent } from 'react';
import { useSearchParams } from 'next/navigation';
import Link from 'next/link';
import { Radar, ArrowRight } from 'lucide-react';
import { getBrowserSupabase } from '@/lib/supabase/browser';
export function LoginForm(){
  const params=useSearchParams(); const [signup,setSignup]=useState(params.get('signup')==='1');
  const [busy,setBusy]=useState(false); const [message,setMessage]=useState(params.get('error')?'Email confirmation failed. Please try signing in.':'');
  async function submit(e:FormEvent<HTMLFormElement>){e.preventDefault(); setBusy(true); setMessage(''); const f=new FormData(e.currentTarget); const email=String(f.get('email')); const password=String(f.get('password')); try {
    const supabase=getBrowserSupabase();
    if(signup){const {data,error}=await supabase.auth.signUp({email,password,options:{data:{full_name:String(f.get('name')),company:String(f.get('company'))},emailRedirectTo:window.location.origin+'/auth/callback'}});if(error)throw error;if(!data.session){setMessage('Check your email to confirm your account. Membership requires administrator approval.');return;}}
    else {const {error}=await supabase.auth.signInWithPassword({email,password});if(error)throw error;}
    window.location.assign('/dashboard');
  }catch(e){setMessage(e instanceof Error?e.message:'Unable to authenticate. Please try again.')}finally{setBusy(false)}}
  return <main className="landing" style={{minHeight:'100vh',display:'grid',placeItems:'center',padding:'24px'}}><section className="card-surface settings-card" style={{width:'100%',maxWidth:460}}><Link className="brand" href="/"><span className="brand-mark"><Radar size={24}/></span><span>interiara<span className="brand-dot">.</span><small>INTENT RADAR</small></span></Link><h1>{signup?'Request membership':'Sign in'}</h1><p className="muted">{signup?'Create an account. Access remains pending until payment and administrator approval.':'Sign in to your real membership workspace.'}</p><form className="form-stack" onSubmit={submit}>{signup&&<><label>Full name<input name="name" required/></label><label>Company<input name="company" required/></label></>}<label>Email<input name="email" type="email" autoComplete="email" required/></label><label>Password<input name="password" type="password" minLength={signup?8:undefined} autoComplete={signup?'new-password':'current-password'} required/></label><button disabled={busy} className="primary full">{busy?'Please wait…':signup?'Create account':'Sign in'} <ArrowRight size={18}/></button></form>{message&&<p role="status" className="notice">{message}</p>}<button className="text-button" onClick={()=>{setSignup(!signup);setMessage('')}}>{signup?'Already registered? Sign in':'New here? Request membership'}</button><Link href="/demo/dashboard" className="subtle-link">Explore sample demo</Link></section></main>
}
