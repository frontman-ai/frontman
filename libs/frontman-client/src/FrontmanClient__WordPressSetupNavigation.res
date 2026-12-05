open WebAPI

@live
let init = () => {
  let storageKey = "frontman:wordpress-launch"
  let find = selector => DomGlobal.document->Document.querySelector(selector)->Null.toOption
  switch find("a#wordpress-launch[data-marker]:not([data-marker=''])") {
  | Some(link) =>
    let marker = link->Element.getAttribute("data-marker")->Null.getOrThrow
    let href = link->Element.getAttribute("href")->Null.getOrThrow
    try {
      DomGlobal.sessionStorage->Storage.setItem(~key=storageKey, ~value=marker)
      DomGlobal.location->Location.replace(href)
    } catch {
    | _ =>
      link->Element.insertAdjacentText(
        ~where=Beforebegin,
        ~data="Tab storage is unavailable. Use Open Frontman in WordPress to connect instead. ",
      )
    }
  | None =>
    find("form[data-wordpress-setup-navigation] input[name=marker]")->Option.forEach(element => {
      let marker = try {
        DomGlobal.sessionStorage->Storage.getItem(storageKey)->Null.toOption
      } catch {
      | _ => None
      }
      switch marker {
      | None | Some("") => ()
      | Some(marker) =>
        let input = element->FrontmanBindings.Bindings__WebAPI.unsafeInputElementFromElement
        input.value = marker
        find("#wordpress-resume-recovery")
        ->Option.getOrThrow
        ->Element.setAttribute(~qualifiedName="hidden", ~value="")
        input.form->Null.getOrThrow->HTMLFormElement.requestSubmit
      }
    })
  }
}
