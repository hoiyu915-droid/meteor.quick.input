#include "../Engine/Quick.hpp"
#include <iostream>
int main(int argc,char **argv) {
    quick::Dictionary dict("Build/Quick.tsv","Data/english.txt");
    for(int i=1;i<argc;i++) {
        std::string query=argv[i];
        bool after=query.rfind("after=",0)==0;
        auto results=after?dict.associate(query.substr(6),{}):dict.suggest(query,{});
        std::cout<<query<<" ["<<(after?"聯想":quick::roots(query))<<"] "<<results.size()<<": ";
        for(size_t p=0;p<std::min<size_t>(results.size(),12);p++){
            auto &item=results[p];
            std::cout<<(p+1)<<"."<<item.text;
            if(item.kind==quick::Kind::Variant) std::cout<<"≈"<<item.code;
            if(!after) std::cout<<(item.kind==quick::Kind::Corrected?"~":item.kind==quick::Kind::Missing?"*":item.kind==quick::Kind::Extension?"+":"")<<"("<<item.used<<")";
            std::cout<<" ";
        }
        std::cout<<"\n";
    }
}
