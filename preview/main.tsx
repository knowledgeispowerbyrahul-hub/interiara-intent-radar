import React,{useState,useEffect} from "react";
import {createRoot} from "react-dom/client";
import {RadarApp} from "../components/radar-app";
const getScreen=():"landing"|"dashboard"|"admin"=>{const route=location.hash.startsWith("#/")?location.hash.slice(1):location.pathname;return route.startsWith("/admin")?"admin":route.startsWith("/dashboard")?"dashboard":"landing"};
function Preview(){const [screen,setScreen]=useState(getScreen);useEffect(()=>{const handle=()=>{setScreen(getScreen());if(location.hash.startsWith("#/"))window.scrollTo(0,0)};window.addEventListener("hashchange",handle);return()=>window.removeEventListener("hashchange",handle)},[]);return <RadarApp key={screen} screen={screen}/>}
createRoot(document.getElementById("root")!).render(<Preview/>);
