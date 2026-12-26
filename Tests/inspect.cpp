#include "../Engine/Quick.hpp"
#include <iostream>
int main(int argc,char **argv) {
    quick::Dictionary dict("Build/Quick.tsv","Data/english.txt");
    for(int i=1;i<argc;i++) {
        auto results=dict.suggest(argv[i],{});
        std::cout<<argv[i]<<" ["<<quick::roots(argv[i])<<"] "<<results.size()<<": ";
        for(size_t p=0;p<std::min<size_t>(results.size(),12);p++){
            auto &item=results[p];
            std::cout<<(p+1)<<"."<<item.text<<(item.kind==quick::Kind::Corrected?"~":item.kind==quick::Kind::Missing?"*":item.kind==quick::Kind::Extension?"+":"")<<"("<<item.used<<") ";
        }
        std::cout<<"\n";
    }
}
