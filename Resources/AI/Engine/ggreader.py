from pathlib import Path
import struct,mmap
class GGReader:
    def __init__(self,path):
        self.path=Path(path).expanduser()
        self._file=self.path.open('rb')
        m=self.m=mmap.mmap(self._file.fileno(),0,access=mmap.ACCESS_COPY)
        assert m.read(4)==b'GGUF'
        def unpack(fmt):return struct.unpack('<'+fmt,m.read(struct.calcsize('<'+fmt)))[0]
        def string():return m.read(unpack('Q')).decode('utf-8','replace')
        def val(kind):
            if kind==8:return string()
            if kind==9:
                t=unpack('I');n=unpack('Q')
                if t in (8,9):return [val(t) for _ in range(n)]
                fmt='<'+str(n)+'BbHhIif?--Qqd'[t]
                return list(struct.unpack(fmt,m.read(struct.calcsize(fmt))))
            return unpack('BbHhIif?--Qqd'[kind])
        ver=unpack('I'); assert ver==3
        tn=unpack('Q');nm=unpack('Q')
        meta=self.meta={}
        for _ in range(nm):
            k=string();meta[k]=val(unpack('I'))
        align=meta.get('general.alignment',32)
        tensors=self.tensors={}
        for _ in range(tn):
            name=string();shape=tuple(unpack('Q') for j in range(unpack('I')))[::-1];tag=unpack('I');offset=unpack('Q')
            tensors[name]=(shape,tag,offset)
        self.start=(m.tell()+align-1)//align*align
        import ctypes as c
        self._buf=c.c_char.from_buffer(self.m)
        self.addr=c.addressof(self._buf)+self.start
        self.lib=c.CDLL(str(Path(__file__).resolve().parent/'ggops.dylib'))
        I,P=c.c_int,c.c_void_p
        self.lib.ggread.argtypes=(P,I,I,I,P,P)
        self.lib.ggread.restype=None
        self.lib.gglinear.argtypes=(P,I,I,I,I,P,P)
        self.lib.gglinear.restype=None
        for key,(shape,tag,off) in self.tensors.items():
            assert tag in (0,8,12)
            if tag!=0:
                assert len(shape)==2 and shape[-1]%256==0
                size=shape[0]*shape[1]//256*(144 if tag==12 else 272)
            else:
                import math
                size=math.prod(shape)*4
            assert off+size+self.start<=len(m)
    def get(self,name):
        import torch,math
        shape,tag,off=self.tensors[name]
        if tag==0:return torch.frombuffer(self.m,dtype=torch.float32,count=math.prod(shape),offset=self.start+off).reshape(shape)
        out=torch.empty(shape,dtype=torch.float32)
        self.lib.ggread(self.addr+off,tag,shape[1],shape[0],None,out.data_ptr())
        return out
    def embed(self,name,ids):
        import torch
        (r,n),tag,off=self.tensors[name]
        idx=torch.as_tensor(ids,dtype=torch.int64,device='cpu').reshape(-1).contiguous()
        if idx.numel() and (idx.min()<0 or idx.max()>=r):raise IndexError(name)
        out=torch.empty((len(idx),n),dtype=torch.float32)
        self.lib.ggread(self.addr+off,tag,n,len(idx),idx.data_ptr(),out.data_ptr())
        return out
    def linear(self,name,x):
        import torch
        (r,n),tag,off=self.tensors[name]
        if x.device.type!='cpu' or x.size(-1)!=n:raise ValueError((name,x.shape))
        if tag==0:return torch.nn.functional.linear(x.float(),self.get(name))
        shape=x.shape[:-1]+(r,)
        x=x.reshape(-1,n).float().contiguous()
        out=torch.empty(shape,dtype=torch.float32)
        if len(x):self.lib.gglinear(self.addr+off,tag,n,r,len(x),x.data_ptr(),out.data_ptr())
        return out
