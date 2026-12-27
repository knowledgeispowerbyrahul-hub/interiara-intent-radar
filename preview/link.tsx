import React from "react";
export default function PreviewLink({href,...rest}:React.AnchorHTMLAttributes<HTMLAnchorElement> & {href:string}) {
 return <a href={href==="/login"?"#/dashboard":href.startsWith("/demo/")?"#"+href.slice(5):href.startsWith("/")?"#"+href:href} {...rest}/>;
}
