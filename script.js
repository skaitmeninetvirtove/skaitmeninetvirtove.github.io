const input=document.querySelector('#search');
const cards=[...document.querySelectorAll('.card[data-search]')];
const empty=document.querySelector('#empty');
if(input&&empty){
  input.addEventListener('input',()=>{
    const q=input.value.trim().toLowerCase();
    let visible=0;
    cards.forEach(card=>{
      const show=!q||card.dataset.search.includes(q);
      card.hidden=!show;
      if(show)visible++;
    });
    empty.hidden=visible!==0;
  });
}
document.querySelectorAll('[data-copy]').forEach(button=>{
  button.addEventListener('click',async()=>{
    const text=button.dataset.copy;
    try{
      await navigator.clipboard.writeText(text);
    }catch(e){
      const area=document.createElement('textarea');
      area.value=text;
      area.style.position='fixed';
      area.style.opacity='0';
      document.body.appendChild(area);
      area.select();
      document.execCommand('copy');
      area.remove();
    }
    button.textContent='Nukopijuota ✓';
    setTimeout(()=>button.textContent='Kopijuoti',1600);
  });
});
