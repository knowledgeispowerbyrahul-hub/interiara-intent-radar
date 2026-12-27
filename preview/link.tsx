import React from "react";
export default function PreviewLink({href,...rest}:React.AnchorHTMLAttributes<HTMLAnchorElement> & {href:string}) {
 return <a href={href.startsWith("/")?"#"+href:href} {...rest}/>;
}
